-- 0323: sales and customer service — the «غير موجودة» list, group A (c07).
-- Nothing here states a law or a rate: every limit is a company setting that starts off, so existing companies keep what they had.
--   1. Several contacts per customer (purchasing, finance, management…), each marked for the quotes, invoices or statements it receives.
--   2. Customer groups: a parent customer and its branches share one credit limit (the group's exposure = their balances + what is
--      left to invoice on their open orders). Each member's usable limit = the lower of its own limit and the group's limit less the
--      other members' exposure, so the existing credit checks (order, delivery, invoice) apply the group with no other change.
--   3. Lead scoring (the company's own points per source, city, value, e-mail/phone, existing customer, form, campaign) and automatic
--      assignment of new unowned leads to the chosen salespeople: in turn, by city, or to the least loaded.
--   4. The sales mailbox read like the support mailbox (read-only IMAP by the scheduled job): a customer's e-mail lands on its record
--      (matched by the contact's, the customer's or the lead's address); an e-mail a salesperson sends with the mailbox in Bcc lands on
--      the recipient's record. Unmatched mail waits in an inbox to be linked by hand. Sending stays from the company's own mailbox.
--   5. Quote revisions: every edit of a quote keeps the previous version (R0, R1 …) with its lines; a rejected quote reopens as a revision.
--   6. Sections, optional lines and alternatives in a quote: only the chosen lines count in the totals and go to the order; the customer
--      may choose them on the quote's page.
--   7. Product configurator: option groups per item (colour, size…) with a price added per option, required groups, checked by the server.
--   8. Backorders: what is left to deliver on open orders, allocated in order date against free stock, with incoming purchases, a promised
--      date, a note and when the customer was told.
--   9. Price rules: a line discount above the company's limit, a price under cost or a margin under the minimum needs a manager's approval
--      (never the person who priced it, unless he is the only manager) before the quote is sent or converted and before the order is
--      delivered or invoiced; or it only warns, as the company chooses. A direct invoice outside the rules is posted only by an approver
--      (recorded) — the salesperson makes an order instead.
-- Already in Waad (not rebuilt): several addresses per customer for billing/shipping with coordinates (0308 party_addresses, the order keeps
-- a copy 0316), and the automatic stop of a customer overdue beyond N days (0310 sales_settings.credit_hold_days, credit_gate).

create or replace function public.c07_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0323: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.c07_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 1. contacts of a customer (or supplier) =================
create table public.party_contacts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade, kind text not null,   -- the party's kind: who sees it follows the party
  name text not null check (length(btrim(name)) between 2 and 120),
  role text not null default 'other' check (role in ('purchasing','finance','management','technical','sales','other')),
  title text check (length(title) <= 120), phone text check (length(phone) <= 30), mobile text check (length(mobile) <= 30),
  email text check (email is null or (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200)),
  gets_quotes boolean not null default false, gets_invoices boolean not null default false, gets_statements boolean not null default false,
  is_primary boolean not null default false, active boolean not null default true, note text check (length(note) <= 300),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index party_contacts_party on public.party_contacts(party_id);
create index party_contacts_co on public.party_contacts(company_id);
create index party_contacts_email on public.party_contacts(company_id, email) where email is not null;
create unique index party_contacts_primary on public.party_contacts(party_id) where is_primary and active;

create or replace function public.party_contact_save(p_party uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.parties; id_ uuid := nullif(p_doc->>'id', '')::uuid; em text := lower(nullif(btrim(coalesce(p_doc->>'email', '')), ''));
  prim boolean := coalesce((p_doc->>'is_primary')::boolean, false); act boolean := coalesce((p_doc->>'active')::boolean, true);
begin
  select * into p from public.parties where id = p_party;
  if not found or not coalesce(public.fin_can(p.company_id, case p.kind when 'customer' then 'sales' else 'purch' end), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.kind = 'customer' and p.company_id in (select public.rep_own_cos()) and not coalesce(p.sales_rep_id in (select public.my_emp_ids()), false) then
    raise exception 'هذا العميل لمندوب آخر' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_doc->>'name', ''))) < 2 then raise exception 'اكتب اسم جهة الاتصال'; end if;
  if em is not null and em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if id_ is null then
    insert into public.party_contacts(company_id, party_id, kind, name) values (p.company_id, p.id, p.kind, btrim(p_doc->>'name')) returning id into id_;
  elsif not exists(select 1 from public.party_contacts where id = id_ and party_id = p_party) then raise exception 'جهة الاتصال غير موجودة';
  end if;
  if prim and act then update public.party_contacts set is_primary = false where party_id = p_party and is_primary and id <> id_; end if;
  update public.party_contacts set name = btrim(p_doc->>'name'), role = coalesce(nullif(p_doc->>'role', ''), 'other'), title = nullif(btrim(coalesce(p_doc->>'title', '')), ''),
    phone = nullif(btrim(coalesce(p_doc->>'phone', '')), ''), mobile = nullif(btrim(coalesce(p_doc->>'mobile', '')), ''), email = em,
    gets_quotes = coalesce((p_doc->>'gets_quotes')::boolean, false), gets_invoices = coalesce((p_doc->>'gets_invoices')::boolean, false),
    gets_statements = coalesce((p_doc->>'gets_statements')::boolean, false), is_primary = prim and act, active = act,
    note = nullif(btrim(coalesce(p_doc->>'note', '')), ''), updated_at = now() where id = id_;
  return id_;
exception when check_violation then raise exception 'أحد حقول جهة الاتصال أطول من المسموح أو غير صحيح';
end $$;

-- ================= 2. customer groups: one credit limit for a parent and its branches =================
alter table public.parties add column if not exists parent_id uuid references public.parties(id) on delete set null,
  add column if not exists group_limit numeric(14,2) check (group_limit is null or group_limit >= 0);
create index if not exists parties_parent on public.parties(parent_id) where parent_id is not null;

-- the group's shape and who may change it (the same people who change a credit limit, 0262)
create or replace function public.party_cgroup_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare h public.parties;
begin
  if tg_op = 'UPDATE' and new.parent_id is not distinct from old.parent_id and new.group_limit is not distinct from old.group_limit then return new; end if;
  if tg_op = 'INSERT' and new.parent_id is null and new.group_limit is null then return new; end if;
  if (select auth.uid()) is not null and not coalesce(public.has_role(new.company_id, array['owner','admin','finance']), false) then
    raise exception 'مجموعة العميل وحدها الائتماني يغيّرهما المالك أو المدير أو المدير المالي' using errcode = '42501'; end if;
  if new.parent_id is not null then
    if new.kind <> 'customer' then raise exception 'المجموعات للعملاء فقط'; end if;
    if new.parent_id = new.id then raise exception 'لا يكون العميل رئيسا لنفسه'; end if;
    select * into h from public.parties where id = new.parent_id;
    if not found or h.company_id <> new.company_id or h.kind <> 'customer' then raise exception 'العميل الرئيسي غير موجود'; end if;
    if h.parent_id is not null then raise exception 'العميل الرئيسي فرع في مجموعة أخرى: اختر رأس المجموعة'; end if;
    if exists(select 1 from public.parties c where c.parent_id = new.id) then raise exception 'هذا العميل رأس مجموعة: انقل فروعه أولا'; end if;
    new.group_limit := null;
  end if;
  return new;
end $$;
revoke all on function public.party_cgroup_guard() from public, anon, authenticated;
create trigger parties_cgroup_guard before insert or update of parent_id, group_limit on public.parties for each row execute function public.party_cgroup_guard();

-- what is left to invoice on a customer's open orders, with VAT (the same figure credit_status uses)
create or replace function public.party_open_orders(p_party uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(round(round((l.qty - l.invoiced) * l.net_price, 2) * (1 + l.vat_rate / 100), 2)), 0)
    from public.sales_order_lines l join public.sales_orders o on o.id = l.order_id where o.party_id = p_party and o.kind = 'order' and o.status = 'open' and l.qty > l.invoiced
$$;
revoke all on function public.party_open_orders(uuid) from public, anon, authenticated;
-- the limit a customer may use: its own, and inside a group never more than the group's limit less the other members' exposure
create or replace function public.credit_eff_limit(p_party uuid) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare p public.parties; hid uuid; gl numeric; oth numeric;
begin
  select * into p from public.parties where id = p_party;
  if not found then return null; end if;
  hid := coalesce(p.parent_id, p.id);
  select group_limit into gl from public.parties where id = hid;
  if gl is null then return p.credit_limit; end if;
  select coalesce(sum(public.party_balance(x.id) + public.party_open_orders(x.id)), 0) into oth from public.parties x where x.id <> p.id and (x.id = hid or x.parent_id = hid);
  return least(p.credit_limit, round(gl - oth, 2));
end $$;
revoke all on function public.credit_eff_limit(uuid) from public, anon, authenticated;
create or replace function public.credit_group_brief(p_party uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when h.group_limit is not null or exists(select 1 from public.parties c where c.parent_id = h.id) then jsonb_build_object('head', h.id, 'head_name', h.name, 'limit', h.group_limit,
    'exposure', (select round(coalesce(sum(public.party_balance(x.id) + public.party_open_orders(x.id)), 0), 2) from public.parties x where x.id = h.id or x.parent_id = h.id),
    'members', (select count(*) from public.parties x where x.id = h.id or x.parent_id = h.id)) end
    from public.parties p join public.parties h on h.id = coalesce(p.parent_id, p.id) where p.id = p_party
$$;
revoke all on function public.credit_group_brief(uuid) from public, anon, authenticated;

select public.c07_patch('public.credit_status(uuid, uuid)', array[
  $q$'limit', p.credit_limit,$q$, $q$'limit', public.credit_eff_limit(p.id), 'own_limit', p.credit_limit, 'group', public.credit_group_brief(p.id),$q$,
  $q$'over', p.credit_limit is not null and bal + oo > p.credit_limit,$q$, $q$'over', public.credit_eff_limit(p.id) is not null and bal + oo > public.credit_eff_limit(p.id),$q$]);
select public.c07_patch('public.credit_gate(uuid, uuid, uuid)', array[
  $q$select credit_limit into lim from public.parties where id = p_party for update;$q$,
  $q$perform 1 from public.parties where id = coalesce((select x.parent_id from public.parties x where x.id = p_party), p_party) for update;   -- a group's orders wait for each other (0323)
  perform 1 from public.parties where id = p_party for update; lim := public.credit_eff_limit(p_party);$q$]);
select public.c07_patch('public.credit_limit_guard()', array[
  $q$select credit_limit into lim from public.parties where id = new.party_id;$q$, $q$lim := public.credit_eff_limit(new.party_id);   -- 0323: the group's limit too$q$]);

create or replace function public.customer_group_set(p_party uuid, p_parent uuid, p_group_limit numeric) returns void
language plpgsql security definer set search_path = public as $$
declare p public.parties;
begin
  select * into p from public.parties where id = p_party and kind = 'customer';
  if not found or not coalesce(public.has_role(p.company_id, array['owner','admin','finance']), false) then raise exception 'مجموعة العميل يحددها المالك أو المدير أو المدير المالي' using errcode = '42501'; end if;
  if p_parent is not null and p_group_limit is not null then raise exception 'حد المجموعة يوضع على رأس المجموعة'; end if;
  if p_group_limit is not null and p_group_limit < 0 then raise exception 'الحد لا يكون سالبا'; end if;
  update public.parties set parent_id = p_parent, group_limit = case when p_parent is null then round(p_group_limit, 2) end where id = p_party;
end $$;

-- the groups with each member's balance, open orders and oldest overdue days; company-wide figures, so every branch is needed
create or replace function public.customer_groups(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.has_role(p_company, array['owner','admin','finance']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  return coalesce((select jsonb_agg(g order by g->>'name') from (
    select jsonb_build_object('id', h.id, 'name', h.name, 'limit', h.group_limit, 'members', (
      select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'head', x.id = h.id, 'own_limit', x.credit_limit, 'balance', round(public.party_balance(x.id), 2), 'open_orders', public.party_open_orders(x.id),
          'overdue_days', (select greatest(coalesce(max(public.riyadh_today() - i.due_date), 0), 0) from public.sales_invoices i where i.party_id = x.id and i.status = 'posted' and i.due_date < public.riyadh_today() and i.total - public.paid_on(i.id) > 0.005))
        order by x.id <> h.id, x.name) from public.parties x where x.id = h.id or x.parent_id = h.id)) g
      from public.parties h where h.company_id = p_company and h.kind = 'customer' and h.parent_id is null
       and (h.group_limit is not null or exists(select 1 from public.parties c where c.parent_id = h.id))) z), '[]'::jsonb);
end $$;

-- ================= 3. lead scoring and automatic assignment =================
create table public.crm_rules (
  company_id uuid primary key references public.companies(id) on delete cascade,
  assign_mode text not null default 'off' check (assign_mode in ('off','round','region','load')),
  assign_all boolean not null default false,        -- also leads entered by someone who is not among the salespeople (imports by a manager)
  reps uuid[] not null default '{}',                -- the salespeople (users) who receive leads
  regions jsonb not null default '{}'::jsonb,       -- {"الرياض": "<user>"} for assignment by city
  rr_pos int not null default 0,
  score_rules jsonb not null default '[]'::jsonb,   -- [{f: source|city|value_min|has_email|has_phone|customer|form|campaign, v, pts}]
  hot_from int not null default 60 check (hot_from between 1 and 1000),
  updated_by uuid, updated_at timestamptz not null default now()
);
alter table public.crm_leads add column if not exists city text check (length(city) <= 80), add column if not exists score int, add column if not exists score_parts jsonb,
  add column if not exists assigned_how text check (assigned_how in ('round','region','load')), add column if not exists assigned_at timestamptz;
create index if not exists crm_leads_score on public.crm_leads(company_id, score desc) where score is not null;

-- pure: the points of one lead under the company's rules (each rule adds its points once)
create or replace function public.crm_score_calc(p_source text, p_city text, p_value numeric, p_email text, p_phone text, p_party uuid, p_form uuid, p_campaign uuid, p_rules jsonb) returns jsonb
language sql immutable set search_path = public as $$
  select jsonb_build_object('score', greatest(0, coalesce(sum((r->>'pts')::int), 0)), 'parts', coalesce(jsonb_agg(jsonb_build_object('f', r->>'f', 'v', r->>'v', 'pts', (r->>'pts')::int)), '[]'::jsonb))
    from jsonb_array_elements(coalesce(p_rules, '[]'::jsonb)) r
   where case r->>'f'
     when 'source' then p_source = r->>'v'
     when 'city' then lower(btrim(coalesce(p_city, ''))) = lower(btrim(coalesce(r->>'v', ''))) and btrim(coalesce(p_city, '')) <> ''
     when 'value_min' then coalesce(p_value, 0) >= coalesce(nullif(r->>'v', '')::numeric, 0) and p_value is not null
     when 'has_email' then p_email is not null
     when 'has_phone' then p_phone is not null
     when 'customer' then p_party is not null
     when 'form' then p_form is not null
     when 'campaign' then p_campaign is not null
     else false end
$$;
-- the salesperson for a new lead: by city when set (else in turn), the least loaded, or in turn; only people still in the company
create or replace function public.crm_pick_rep(p_company uuid, p_city text) returns table(rep uuid, how text)
language plpgsql security definer set search_path = public as $$
declare r public.crm_rules; live uuid[]; u uuid; n int;
begin
  select * into r from public.crm_rules where company_id = p_company for update;
  if not found or r.assign_mode = 'off' then return; end if;
  live := array(select x from unnest(r.reps) with ordinality t(x, o) where exists(select 1 from public.members m where m.company_id = p_company and m.user_id = x) order by o);
  n := coalesce(array_length(live, 1), 0);
  if n = 0 then return; end if;
  if r.assign_mode = 'region' and btrim(coalesce(p_city, '')) <> '' then
    select (e.value #>> '{}')::uuid into u from jsonb_each(r.regions) e where lower(btrim(e.key)) = lower(btrim(p_city)) limit 1;
    if u is not null and u = any(live) then rep := u; how := 'region'; return next; return; end if;
  end if;
  if r.assign_mode = 'load' then
    select x into u from unnest(live) with ordinality t(x, o)
     order by (select count(*) from public.crm_leads l where l.company_id = p_company and l.owner_id = x and l.stage not in ('won','lost')), o limit 1;
    rep := u; how := 'load'; return next; return;
  end if;
  rep := live[(r.rr_pos % n) + 1]; how := 'round';
  update public.crm_rules set rr_pos = (rr_pos + 1) % 1000000 where company_id = p_company;
  return next;
end $$;
revoke all on function public.crm_pick_rep(uuid, text) from public, anon, authenticated;

create or replace function public.crm_leads_score() returns trigger
language plpgsql security definer set search_path = public as $$
declare r public.crm_rules; s jsonb; pc text; pk record;
begin
  select * into r from public.crm_rules where company_id = new.company_id;
  if not found then return new; end if;
  pc := coalesce(nullif(btrim(coalesce(new.city, '')), ''), (select p.city from public.parties p where p.id = new.party_id));
  if jsonb_array_length(r.score_rules) > 0 then
    s := public.crm_score_calc(new.source, pc, new.value, new.email, new.phone, new.party_id, new.form_id, new.campaign_id, r.score_rules);
    new.score := (s->>'score')::int; new.score_parts := s->'parts';
  end if;
  if tg_op = 'INSERT' and r.assign_mode <> 'off' and new.stage not in ('won','lost')
     and (new.owner_id is null or (r.assign_all and not (new.owner_id = any(r.reps)) and new.company_id not in (select public.rep_own_cos()))) then
    select * into pk from public.crm_pick_rep(new.company_id, pc);
    if pk.rep is not null then new.owner_id := pk.rep; new.assigned_how := pk.how; new.assigned_at := now(); end if;
  end if;
  return new;
end $$;
revoke all on function public.crm_leads_score() from public, anon, authenticated;
create trigger crm_leads_score before insert or update of source, city, value, email, phone, party_id, campaign_id on public.crm_leads for each row execute function public.crm_leads_score();

-- the CRM rules: owner, admin or a sales manager named in the sales settings
create or replace function public.crm_rules_can(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin']), false)
      or (coalesce(public.fin_can(p_company, 'sales'), false) and coalesce((select auth.uid()) = any((public.sales_cfg(p_company)).rep_managers), false)) $$;
revoke all on function public.crm_rules_can(uuid) from public, anon, authenticated;
create or replace function public.crm_rules_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare x jsonb := coalesce(p, '{}'); reps uuid[]; e record; r jsonb;
begin
  if not coalesce(public.crm_rules_can(p_company), false) then raise exception 'قواعد توزيع العملاء يضعها المالك أو المدير أو مدير المبيعات' using errcode = '42501'; end if;
  reps := array(select v::uuid from jsonb_array_elements_text(coalesce(x->'reps', '[]')) v);
  if exists(select 1 from unnest(reps) u where not exists(select 1 from public.members m where m.company_id = p_company and m.user_id = u)) then raise exception 'أحد المندوبين ليس في المنشأة'; end if;
  if coalesce(x->>'assign_mode', 'off') <> 'off' and coalesce(array_length(reps, 1), 0) = 0 then raise exception 'اختر مندوبا واحدا على الأقل'; end if;
  for e in select * from jsonb_each(coalesce(x->'regions', '{}')) loop
    if length(btrim(e.key)) < 2 or not ((e.value #>> '{}')::uuid = any(reps)) then raise exception 'كل مدينة لمندوب من المختارين'; end if;
  end loop;
  if jsonb_array_length(coalesce(x->'score_rules', '[]')) > 30 then raise exception 'ثلاثون قاعدة على الأكثر'; end if;
  for r in select * from jsonb_array_elements(coalesce(x->'score_rules', '[]')) loop
    if coalesce(r->>'f', '') not in ('source','city','value_min','has_email','has_phone','customer','form','campaign') or (r->>'pts') is null
       or (r->>'pts')::int not between -100 and 100 then raise exception 'قاعدة نقاط غير صحيحة'; end if;
  end loop;
  insert into public.crm_rules(company_id, assign_mode, assign_all, reps, regions, score_rules, hot_from, updated_by, updated_at)
  values (p_company, coalesce(x->>'assign_mode', 'off'), coalesce((x->>'assign_all')::boolean, false), reps, coalesce(x->'regions', '{}'), coalesce(x->'score_rules', '[]'),
          coalesce(nullif(x->>'hot_from', '')::int, 60), (select auth.uid()), now())
  on conflict (company_id) do update set assign_mode = excluded.assign_mode, assign_all = excluded.assign_all, reps = excluded.reps, regions = excluded.regions,
    score_rules = excluded.score_rules, hot_from = excluded.hot_from, updated_by = excluded.updated_by, updated_at = now();
end $$;
-- the open leads scored again, and open leads without a salesperson assigned now
create or replace function public.crm_rescore(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r public.crm_rules; n int := 0; rw record; pk record;
begin
  if not coalesce(public.crm_rules_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into r from public.crm_rules where company_id = p_company;
  if not found then return 0; end if;
  update public.crm_leads l set score = (z.s->>'score')::int, score_parts = z.s->'parts'
    from (select x.id, public.crm_score_calc(x.source, coalesce(nullif(btrim(coalesce(x.city, '')), ''), p.city), x.value, x.email, x.phone, x.party_id, x.form_id, x.campaign_id, r.score_rules) s
            from public.crm_leads x left join public.parties p on p.id = x.party_id where x.company_id = p_company and x.stage not in ('won','lost')) z
   where l.id = z.id;
  get diagnostics n = row_count;
  if r.assign_mode <> 'off' then
    for rw in select x.id, coalesce(nullif(btrim(coalesce(x.city, '')), ''), p.city) c from public.crm_leads x left join public.parties p on p.id = x.party_id
              where x.company_id = p_company and x.owner_id is null and x.stage not in ('won','lost') order by x.created_at loop
      select * into pk from public.crm_pick_rep(p_company, rw.c);
      exit when pk.rep is null;
      update public.crm_leads set owner_id = pk.rep, assigned_how = pk.how, assigned_at = now() where id = rw.id;
    end loop;
  end if;
  return n;
end $$;

-- ================= 4. the sales mailbox =================
create table public.sales_mailboxes (
  company_id uuid primary key references public.companies(id) on delete cascade,
  email text not null check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200),
  host text not null check (host ~ '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$' and length(host) <= 120),
  port int not null default 993 check (port = 993), username text not null check (length(username) between 3 and 200),
  enabled boolean not null default true, since date not null default current_date,
  last_check_at timestamptz, last_status text check (last_status in ('ok','auth','connect','error')), last_count int not null default 0, total int not null default 0,
  updated_by uuid default auth.uid(), updated_at timestamptz not null default now()
);
create table public.sales_mailbox_secrets (company_id uuid primary key references public.companies(id) on delete cascade, secret text not null check (length(secret) between 4 and 200));
create table public.sales_mail_seen (company_id uuid not null references public.companies(id) on delete cascade, k text not null check (length(k) <= 400), at timestamptz not null default now(), primary key (company_id, k));
create table public.sales_mails (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  at timestamptz not null default now(), direction text not null default 'in' check (direction in ('in','out')),
  from_name text check (length(from_name) <= 200), from_email text check (length(from_email) <= 200), to_emails text check (length(to_emails) <= 1000),
  subject text check (length(subject) <= 300), body text check (length(body) <= 5000),
  party_id uuid references public.parties(id) on delete set null, contact_id uuid references public.party_contacts(id) on delete set null,
  lead_id uuid references public.crm_leads(id) on delete set null,
  rep_emp uuid, rep_user uuid, linked_by text check (linked_by in ('auto','manual')), linked_at timestamptz, ignored boolean not null default false
);
create index sales_mails_co on public.sales_mails(company_id, at desc);
create index sales_mails_party on public.sales_mails(party_id) where party_id is not null;
create index sales_mails_lead on public.sales_mails(lead_id) where lead_id is not null;

create or replace function public.sales_mail_mgr(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin']), false)
      or (coalesce(public.fin_can(p_company, 'sales'), false) and coalesce((select auth.uid()) = any((public.sales_cfg(p_company)).rep_managers), false)) $$;
revoke all on function public.sales_mail_mgr(uuid) from public, anon, authenticated;
create or replace function public.sales_mailbox_set(p_company uuid, p_email text, p_host text, p_username text, p_password text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.sales_mail_mgr(p_company), false) then raise exception 'يربط بريد المبيعات المالك أو المدير أو مدير المبيعات' using errcode = '42501'; end if;
  if p_email is null or btrim(p_email) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if lower(btrim(coalesce(p_host, ''))) ~ '(outlook|office365|hotmail|live)\.com$' then raise exception 'بريد مايكروسوفت لا يقبل كلمات مرور التطبيقات للقراءة، ولا يمكن ربطه بهذه الطريقة'; end if;
  if not exists(select 1 from public.sales_mailbox_secrets where company_id = p_company) and length(coalesce(p_password, '')) < 4 then raise exception 'أدخل كلمة مرور التطبيق'; end if;
  insert into public.sales_mailboxes(company_id, email, host, username, enabled, since, updated_by, updated_at)
  values (p_company, lower(btrim(p_email)), lower(btrim(p_host)), btrim(coalesce(nullif(btrim(p_username), ''), p_email)), true, public.riyadh_today() - 2, (select auth.uid()), now())
  on conflict (company_id) do update set email = excluded.email, host = excluded.host, username = excluded.username, enabled = true, last_status = null, last_check_at = null, updated_by = excluded.updated_by, updated_at = now();
  if length(coalesce(p_password, '')) >= 4 then
    insert into public.sales_mailbox_secrets(company_id, secret) values (p_company, regexp_replace(p_password, '\s', '', 'g')) on conflict (company_id) do update set secret = excluded.secret;
  end if;
exception when check_violation then raise exception 'تحقق من البريد وخادم IMAP';
end $$;
create or replace function public.sales_mailbox_off(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.sales_mail_mgr(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.sales_mailboxes set enabled = false, updated_by = (select auth.uid()), updated_at = now() where company_id = p_company;
  delete from public.sales_mailbox_secrets where company_id = p_company;
end $$;
-- for the job only (.github/scripts/support_mail.py, run('sales'))
create or replace function public.sales_mailboxes_due() returns table(company_id uuid, email text, host text, port int, username text, secret text, since date)
language sql stable security definer set search_path = public as $$
  select m.company_id, m.email, m.host, m.port, m.username, s.secret, greatest(m.since, public.riyadh_today() - 7)
    from public.sales_mailboxes m join public.sales_mailbox_secrets s on s.company_id = m.company_id where m.enabled and public.module_on(m.company_id, 'sales')
$$;
create or replace function public.sales_mailbox_result(p_company uuid, p_status text, p_count int) returns void
language sql security definer set search_path = public as $$
  update public.sales_mailboxes set last_check_at = now(), last_status = p_status, last_count = coalesce(p_count, 0), total = total + coalesce(p_count, 0) where company_id = p_company;
  delete from public.sales_mail_seen where company_id = p_company and at < now() - interval '90 days';
$$;
create or replace function public.sales_mail_skip(p_company uuid, p_key text) returns void
language sql security definer set search_path = public as $$
  insert into public.sales_mail_seen(company_id, k) values (p_company, left(p_key, 400)) on conflict do nothing;
$$;
-- the record an address belongs to: a contact of a customer, a customer, else the latest open lead
create or replace function public.sales_mail_who(p_company uuid, p_email text) returns table(party uuid, contact uuid, lead uuid)
language plpgsql stable security definer set search_path = public as $$
declare em text := lower(btrim(coalesce(p_email, '')));
begin
  if em = '' then return; end if;
  select c.party_id, c.id into party, contact from public.party_contacts c where c.company_id = p_company and c.kind = 'customer' and c.email = em and c.active order by c.is_primary desc, c.created_at limit 1;
  if party is null then select p.id into party from public.parties p where p.company_id = p_company and p.kind = 'customer' and lower(p.email) = em order by p.active desc, p.created_at limit 1; end if;
  select l.id into lead from public.crm_leads l where l.company_id = p_company and l.stage not in ('won','lost') and (l.email = em or (party is not null and l.party_id = party)) order by l.created_at desc limit 1;
  if party is null and lead is null then return; end if;
  return next;
end $$;
revoke all on function public.sales_mail_who(uuid, text) from public, anon, authenticated;
-- the salesperson a mail belongs to: the customer's rep, else the lead's owner
create or replace function public.sales_mail_place(p_id uuid, p_party uuid, p_contact uuid, p_lead uuid, p_how text) returns void
language plpgsql security definer set search_path = public as $$
declare m public.sales_mails; ru uuid;
begin
  select * into m from public.sales_mails where id = p_id;
  ru := (select owner_id from public.crm_leads where id = p_lead);
  update public.sales_mails set party_id = p_party, contact_id = p_contact, lead_id = p_lead, linked_by = p_how, linked_at = now(),
    rep_emp = (select sales_rep_id from public.parties where id = p_party), rep_user = ru where id = p_id;
  if p_lead is not null then
    insert into public.crm_activities(company_id, lead_id, kind, done, done_at, note, user_id)
    values (m.company_id, p_lead, 'email', true, m.at, left(case m.direction when 'in' then '✉ ← ' else '✉ → ' end || coalesce(nullif(m.subject, ''), '(بدون عنوان)') || coalesce(E'\n' || nullif(left(m.body, 600), ''), ''), 1000), null);
  end if;
end $$;
revoke all on function public.sales_mail_place(uuid, uuid, uuid, uuid, text) from public, anon, authenticated;
-- one message (job): kept once; from a customer → its record; from a member of the company → the first recipient that is known.
-- «Outgoing» only on the company's verified path: the From address is a member's login AND the receiving server authenticated it
-- (p_auth = 'pass': DMARC, or DKIM/SPF aligned with the From domain — support_mail.py auth_of()). Anything else, a forged
-- "From: salesperson@company" included, is filed as incoming from that address. A message with no To/Cc address (Bcc only) is kept
-- unmatched; it never stops the import.
create or replace function public.sales_mail_add(p_company uuid, p_key text, p_from_name text, p_from_email text, p_subject text, p_body text, p_to text default null, p_auth text default null) returns text
language plpgsql security definer set search_path = public as $$
declare em text := lower(btrim(coalesce(p_from_email, ''))); dir text := 'in'; a text; nid uuid; tos text[]; wp uuid; wc uuid; wl uuid;
begin
  if exists(select 1 from public.sales_mail_seen where company_id = p_company and k = left(p_key, 400)) then return 'seen'; end if;
  insert into public.sales_mail_seen(company_id, k) values (p_company, left(p_key, 400));
  if (select count(*) from public.sales_mails where company_id = p_company and at > now() - interval '1 day') >= 500 then return 'seen'; end if;
  tos := array(select lower(m[1]) from regexp_matches(coalesce(p_to, ''), '([^\s<>,;"]+@[^\s<>,;"]+\.[^\s<>,;"]+)', 'g') m);
  if em <> '' and coalesce(p_auth, '') = 'pass'
     and exists(select 1 from public.members mb join auth.users u on u.id = mb.user_id where mb.company_id = p_company and lower(u.email) = em) then dir := 'out'; end if;
  insert into public.sales_mails(company_id, direction, from_name, from_email, to_emails, subject, body)
  values (p_company, dir, left(nullif(btrim(coalesce(p_from_name, '')), ''), 200), left(nullif(em, ''), 200), left(nullif(array_to_string(tos, ', '), ''), 1000),
          left(nullif(btrim(coalesce(p_subject, '')), ''), 300), left(nullif(btrim(coalesce(p_body, '')), ''), 5000)) returning id into nid;
  if dir = 'in' then select w.party, w.contact, w.lead into wp, wc, wl from public.sales_mail_who(p_company, em) w;
  else
    foreach a in array coalesce(tos, '{}') loop
      select w.party, w.contact, w.lead into wp, wc, wl from public.sales_mail_who(p_company, a) w;
      exit when wp is not null or wl is not null;
    end loop;
  end if;
  if wp is not null or wl is not null then perform public.sales_mail_place(nid, wp, wc, wl, 'auto'); end if;
  return 'new';
end $$;
-- a mail nobody matched: linked by hand to a customer and/or a lead, or put aside
create or replace function public.sales_mail_link(p_id uuid, p_party uuid, p_lead uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.sales_mails;
begin
  select * into m from public.sales_mails where id = p_id for update;
  if not found or not coalesce(public.fin_can(m.company_id, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.company_id in (select public.rep_own_cos()) and not (coalesce(m.rep_emp in (select public.my_emp_ids()), false) or coalesce(m.rep_user = (select auth.uid()), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_party is null and p_lead is null then
    update public.sales_mails set ignored = true where id = p_id; return; end if;
  if p_party is not null and not exists(select 1 from public.parties where id = p_party and company_id = m.company_id and kind = 'customer') then raise exception 'العميل غير موجود'; end if;
  if p_lead is not null and not exists(select 1 from public.crm_leads where id = p_lead and company_id = m.company_id) then raise exception 'الفرصة غير موجودة'; end if;
  perform public.sales_mail_place(p_id, p_party, null, p_lead, 'manual');
  update public.sales_mails set ignored = false where id = p_id;
end $$;

-- ================= 5–7. quote revisions, sections / optional lines / alternatives, configured products =================
alter table public.sales_orders add column if not exists rev int not null default 0, add column if not exists rev_fresh boolean not null default false;
alter table public.sales_order_lines add column if not exists section text check (length(section) <= 120), add column if not exists opt boolean not null default false,
  add column if not exists alt text check (length(alt) <= 40), add column if not exists picked boolean not null default true,
  add column if not exists config jsonb, add column if not exists cfg_add numeric(14,4);
create table public.sales_quote_revs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  order_id uuid not null references public.sales_orders(id) on delete cascade,
  rev int not null, snap jsonb not null, note text check (length(note) <= 300),
  by_user uuid default auth.uid(), at timestamptz not null default now(), unique (order_id, rev)
);
create index sales_quote_revs_co on public.sales_quote_revs(company_id);

-- the options of a configurable item: groups (colour, size…), one option per group, some groups required, a price added per option
create table public.item_options (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete cascade,
  grp text not null check (length(btrim(grp)) between 1 and 60), grp_en text check (length(grp_en) <= 60),
  name text not null check (length(btrim(name)) between 1 and 80), name_en text check (length(name_en) <= 80),
  price_add numeric(14,4) not null default 0, required boolean not null default false, pos int not null default 0, active boolean not null default true,
  created_at timestamptz not null default now(), unique (item_id, grp, name)
);
create index item_options_co on public.item_options(company_id);

create or replace function public.item_options_set(p_item uuid, p_opts jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare it public.items; o jsonb; n int := 0; req text[];
begin
  select * into it from public.items where id = p_item;
  if not found or not (coalesce(public.fin_can(it.company_id, 'sales'), false) or coalesce(public.fin_can(it.company_id, 'items'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_opts, '[]')) <> 'array' or jsonb_array_length(coalesce(p_opts, '[]')) > 200 then raise exception 'مئتا خيار على الأكثر'; end if;
  req := array(select distinct btrim(x->>'grp') from jsonb_array_elements(coalesce(p_opts, '[]')) x where coalesce((x->>'required')::boolean, false));
  update public.item_options set active = false where item_id = p_item;
  for o in select * from jsonb_array_elements(coalesce(p_opts, '[]')) loop
    if length(btrim(coalesce(o->>'grp', ''))) < 1 or length(btrim(coalesce(o->>'name', ''))) < 1 then raise exception 'اكتب المجموعة والخيار'; end if;
    -- an option that lowers the price lowers the reference of the discount check: only who approves discounts sets or changes one
    if round(coalesce(nullif(o->>'add', '')::numeric, 0), public.price_dec(it.company_id)) < 0 and not coalesce(public.price_can_approve(it.company_id), false)
       and not exists(select 1 from public.item_options x where x.item_id = it.id and x.grp = btrim(o->>'grp') and x.name = btrim(o->>'name')
                        and x.price_add = round(coalesce(nullif(o->>'add', '')::numeric, 0), public.price_dec(it.company_id))) then
      raise exception 'الخيار الذي يُنقص السعر يضعه من يعتمد الخصومات' using errcode = '42501'; end if;
    insert into public.item_options(company_id, item_id, grp, grp_en, name, name_en, price_add, required, pos, active)
    values (it.company_id, it.id, btrim(o->>'grp'), nullif(btrim(coalesce(o->>'grp_en', '')), ''), btrim(o->>'name'), nullif(btrim(coalesce(o->>'name_en', '')), ''),
            round(coalesce(nullif(o->>'add', '')::numeric, 0), public.price_dec(it.company_id)), btrim(o->>'grp') = any(req), n, true)
    on conflict (item_id, grp, name) do update set grp_en = excluded.grp_en, name_en = excluded.name_en, price_add = excluded.price_add, required = excluded.required, pos = excluded.pos, active = true;
    n := n + 1;
  end loop;
  return n;
exception when check_violation then raise exception 'أحد الخيارات أطول من المسموح';
end $$;
-- internal: the configuration chosen on a line, checked: {opts:[{grp,name,add}], add} or null for an item without options
create or replace function public.cfg_check(p_item uuid, p_cfg jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e jsonb; op public.item_options; seen text[] := '{}'; outj jsonb := '[]'; ad numeric := 0; g text;
begin
  if jsonb_typeof(coalesce(p_cfg, '[]')) <> 'array' then raise exception 'إعداد الصنف غير صحيح'; end if;
  if jsonb_array_length(coalesce(p_cfg, '[]')) = 0 and not exists(select 1 from public.item_options where item_id = p_item and active) then return null; end if;
  for e in select * from jsonb_array_elements(coalesce(p_cfg, '[]')) loop
    select * into op from public.item_options where item_id = p_item and active and grp = btrim(coalesce(e->>'grp', '')) and name = btrim(coalesce(e->>'name', ''));
    if not found then raise exception 'خيار غير متاح لهذا الصنف: %', coalesce(e->>'name', ''); end if;
    if op.grp = any(seen) then raise exception 'خيار واحد في المجموعة «%»', op.grp; end if;
    seen := seen || op.grp; ad := ad + op.price_add;
    outj := outj || jsonb_build_object('grp', op.grp, 'name', op.name, 'add', op.price_add);
  end loop;
  select min(grp) into g from public.item_options where item_id = p_item and active and required and not (grp = any(seen));
  if g is not null then raise exception 'اختر «%» لهذا الصنف', g; end if;
  return jsonb_build_object('opts', outj, 'add', ad);
end $$;
revoke all on function public.cfg_check(uuid, jsonb) from public, anon, authenticated;

-- internal: one alternative chosen per group (the first when none); the totals from the chosen lines only
create or replace function public.so_alt_fix(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare g record;
begin
  for g in select alt, count(*) filter (where picked) np, min(id) first from public.sales_order_lines where order_id = p_id and alt is not null group by alt loop
    if g.np > 1 then raise exception 'اختر بديلا واحدا في المجموعة «%»', g.alt; end if;
    if g.np = 0 then update public.sales_order_lines set picked = true where id = g.first; end if;
  end loop;
end $$;
revoke all on function public.so_alt_fix(uuid) from public, anon, authenticated;
create or replace function public.so_totals(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders; pd int; sub numeric; disc numeric; v numeric; fxs numeric;
begin
  select * into o from public.sales_orders where id = p_id;
  pd := public.price_dec(o.company_id);
  select coalesce(sum(amount), 0), coalesce(sum(round(qty * unit_price, 2) - amount), 0), coalesce(sum(vat), 0),
         sum(case when fx_price is not null then round(qty * round(fx_price * (1 - disc_pct / 100), pd), 2) + round(round(qty * round(fx_price * (1 - disc_pct / 100), pd), 2) * vat_rate / 100, 2) end)
    into sub, disc, v, fxs from public.sales_order_lines where order_id = p_id and picked;
  update public.sales_orders set subtotal = sub, discount = disc, vat = v, total = sub + v, fx_total = case when currency is not null then fxs end, updated_at = now() where id = p_id;
end $$;
revoke all on function public.so_totals(uuid) from public, anon, authenticated;

select public.c07_patch('public.so_fill_lines(uuid, uuid, jsonb)', array[
  $q$fxs numeric := 0; fa numeric;$q$, $q$fxs numeric := 0; fa numeric; op boolean; al text; pk boolean; cfg jsonb;$q$,
  $q$if vr not in (0, 15) then raise exception 'نسبة الضريبة 15%% أو 0%%'; end if;$q$,
  $q$if vr not in (0, 15) then raise exception 'نسبة الضريبة 15%% أو 0%%'; end if;
    -- 0323: sections, optional lines and alternatives (quotes only), the item's configuration checked
    op := coalesce((l->>'opt')::boolean, false); al := nullif(btrim(coalesce(l->>'alt', '')), '');
    if o.kind = 'order' and (op or al is not null) then raise exception 'البنود الاختيارية والبدائل في عروض الأسعار فقط'; end if;
    if op and al is not null then raise exception 'البند إما اختياري أو بديل'; end if;
    pk := case when op or al is not null then coalesce((l->>'picked')::boolean, false) else true end;
    cfg := public.cfg_check(it.id, case when jsonb_typeof(l->'config') = 'array' then l->'config' else '[]'::jsonb end);$q$,
  $q$amount, vat, fx_price)$q$, $q$amount, vat, fx_price, section, opt, alt, picked, config, cfg_add)$q$,
  $q$vr, amt, vt, fxp);$q$, $q$vr, amt, vt, fxp, left(nullif(btrim(coalesce(l->>'section', '')), ''), 120), op, left(al, 40), pk, cfg->'opts', (cfg->>'add')::numeric);$q$,
  $q$update public.sales_orders set subtotal = sub, discount = disc, vat = v_vat, total = sub + v_vat, fx_total = case when currency is not null then fxs end, updated_at = now() where id = p_id;$q$,
  $q$perform public.so_alt_fix(p_id); perform public.so_totals(p_id);   -- 0323: the chosen lines only$q$]);

-- internal: keep the quote as it is now (header and lines) before it changes; the number gets the next revision
create or replace function public.quote_rev_snap(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders;
begin
  select * into o from public.sales_orders where id = p_id;
  if o.rev_fresh then update public.sales_orders set rev_fresh = false where id = p_id; return; end if;   -- reopened: already kept
  insert into public.sales_quote_revs(company_id, order_id, rev, snap, note)
  values (o.company_id, o.id, o.rev, jsonb_build_object('doc', to_jsonb(o) - 'accept_token', 'lines', coalesce((select jsonb_agg(to_jsonb(l) order by l.id) from public.sales_order_lines l where l.order_id = p_id), '[]'::jsonb)),
          left(nullif(btrim(coalesce(p_note, '')), ''), 300));
  update public.sales_orders set rev = rev + 1 where id = p_id;
end $$;
revoke all on function public.quote_rev_snap(uuid, text) from public, anon, authenticated;
-- a quote the customer rejected is reopened as a new revision (the rejected one kept); the link stays the same
create or replace function public.quote_reopen(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders;
begin
  select * into o from public.sales_orders where id = p_id and kind = 'quote' for update;
  if not found then raise exception 'العرض غير موجود'; end if;
  perform public.require_fin(o.company_id, 'sales');
  if not coalesce(public.branch_ok(o.company_id, o.branch_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status <> 'rejected' then raise exception 'يُعاد فتح العرض المرفوض فقط؛ المفتوح يُعدَّل مباشرة'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب المراجعة'; end if;
  perform public.quote_rev_snap(p_id, p_note);
  update public.sales_orders set status = 'open', reason = null, decided_by_name = null, decided_at = null, rev_fresh = true,
    valid_until = greatest(valid_until, public.riyadh_today() + 7), updated_at = now() where id = p_id;
end $$;

-- choosing an optional line or an alternative: staff, or the customer on the quote's page
create or replace function public.quote_pick_do(p_id uuid, p_line bigint, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare l public.sales_order_lines;
begin
  select * into l from public.sales_order_lines where id = p_line and order_id = p_id;
  if not found or not (l.opt or l.alt is not null) then raise exception 'البند ليس اختياريا ولا بديلا'; end if;
  if l.opt then update public.sales_order_lines set picked = coalesce(p_on, false) where id = p_line;
  elsif coalesce(p_on, false) then
    update public.sales_order_lines set picked = (id = p_line) where order_id = p_id and alt = l.alt;
  else raise exception 'اختر بديلا آخر بدلا منه'; end if;
  perform public.so_totals(p_id);
end $$;
revoke all on function public.quote_pick_do(uuid, bigint, boolean) from public, anon, authenticated;
create or replace function public.quote_pick(p_id uuid, p_line bigint, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders;
begin
  select * into o from public.sales_orders where id = p_id and kind = 'quote' for update;
  if not found then raise exception 'العرض غير موجود'; end if;
  perform public.require_fin(o.company_id, 'sales');
  if not coalesce(public.branch_ok(o.company_id, o.branch_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status not in ('open','accepted') then raise exception 'العرض مقفل'; end if;
  perform public.quote_pick_do(p_id, p_line, p_on);
end $$;
create or replace function public.quote_pick_public(p_token text, p_line bigint, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'رابط غير صحيح'; end if;
  select * into o from public.sales_orders where accept_token = p_token and kind = 'quote' for update;
  if not found then raise exception 'رابط غير صحيح'; end if;
  if o.status <> 'open' or o.valid_until < current_date then raise exception 'العرض لم يعد مفتوحا'; end if;
  if o.price_appr in ('pending','rejected') then raise exception 'العرض قيد المراجعة لدى الشركة — تواصل معها'; end if;
  perform public.quote_pick_do(o.id, p_line, p_on);
end $$;

-- ================= 8. backorders =================
create table public.backorder_notes (
  line_id bigint primary key references public.sales_order_lines(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade, order_id uuid not null references public.sales_orders(id) on delete cascade,
  promised_on date, note text check (length(note) <= 300), notified_at timestamptz, notified_by uuid,
  updated_by uuid default auth.uid(), updated_at timestamptz not null default now()
);
create index backorder_notes_co on public.backorder_notes(company_id);

-- what is left to deliver on open orders (stock items), oldest order first against the free stock of its warehouse:
-- ready (can ship all now), partial, waiting; with open purchase quantities and their earliest expected date
create or replace function public.backorder_list(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare bs uuid[]; mine boolean; r record; av jsonb := '{}'; inc jsonb := '{}'; k text; a numeric; sh numeric; outj jsonb := '[]'; ii jsonb;
begin
  if not (coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.fin_can(p_company, 'stock'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  bs := public.branch_scope(p_company); mine := p_company in (select public.rep_own_cos());
  for r in select l.id, l.order_id, o.no, o.date, o.party_id, p.name pname, p.phone, p.email, l.item_id, i.code, i.name iname, i.unit, l.qty, l.delivered, l.invoiced,
                  l.qty - l.delivered lft, coalesce(o.warehouse_id, public.wh_default(p_company)) wh, n.promised_on, n.note, n.notified_at, o.sales_rep_id
             from public.sales_order_lines l join public.sales_orders o on o.id = l.order_id join public.parties p on p.id = o.party_id join public.items i on i.id = l.item_id
             left join public.backorder_notes n on n.line_id = l.id
            where o.company_id = p_company and o.kind = 'order' and o.status = 'open' and l.qty > l.delivered and i.type = 'stock'
              and (bs is null or coalesce(o.branch_id = any(bs), false))
              and (not mine or coalesce(o.sales_rep_id in (select public.my_emp_ids()), false))
            order by o.date, o.no, l.id limit 3000 loop
    k := r.item_id || ':' || coalesce(r.wh::text, '');
    if not av ? k then av := av || jsonb_build_object(k, greatest(coalesce(public.wh_free(r.item_id, r.wh), 0), 0)); end if;
    a := (av->>k)::numeric; sh := greatest(0, least(a, r.lft)); av := jsonb_set(av, array[k], to_jsonb(a - sh));
    if not inc ? r.item_id::text then
      select jsonb_build_object('qty', coalesce(sum(pl.qty - pl.received), 0), 'eta', min(po.expected_date)) into ii from public.purchase_order_lines pl join public.purchase_orders po on po.id = pl.order_id
       where po.company_id = p_company and po.status = 'open' and pl.item_id = r.item_id and pl.qty > pl.received;
      inc := inc || jsonb_build_object(r.item_id::text, ii); end if;
    outj := outj || jsonb_build_object('line', r.id, 'order', r.order_id, 'no', r.no, 'date', r.date, 'party', r.party_id, 'party_name', r.pname, 'phone', r.phone, 'email', r.email,
      'item', r.item_id, 'code', r.code, 'name', r.iname, 'unit', r.unit, 'qty', r.qty, 'delivered', r.delivered, 'invoiced', r.invoiced, 'left', r.lft, 'ship_now', sh,
      'status', case when sh >= r.lft then 'ready' when sh > 0 then 'partial' else 'waiting' end, 'incoming', inc->r.item_id::text,
      'promised_on', r.promised_on, 'note', r.note, 'notified_at', r.notified_at, 'late', r.promised_on < public.riyadh_today());
  end loop;
  return outj;
end $$;
create or replace function public.backorder_note_set(p_line bigint, p_promised date, p_note text, p_notified boolean) returns void
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders;
begin
  select x.* into o from public.sales_orders x join public.sales_order_lines l on l.order_id = x.id where l.id = p_line;
  if not found or not coalesce(public.fin_can(o.company_id, 'sales'), false) or not coalesce(public.branch_ok(o.company_id, o.branch_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.company_id in (select public.rep_own_cos()) and not coalesce(o.sales_rep_id in (select public.my_emp_ids()), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_promised is not null and p_promised < o.date then raise exception 'الموعد بعد تاريخ الأمر'; end if;
  insert into public.backorder_notes(line_id, company_id, order_id, promised_on, note, notified_at, notified_by)
  values (p_line, o.company_id, o.id, p_promised, left(nullif(btrim(coalesce(p_note, '')), ''), 300), case when p_notified then now() end, case when p_notified then (select auth.uid()) end)
  on conflict (line_id) do update set promised_on = excluded.promised_on, note = excluded.note,
    notified_at = case when p_notified then now() else backorder_notes.notified_at end, notified_by = case when p_notified then (select auth.uid()) else backorder_notes.notified_by end,
    updated_by = (select auth.uid()), updated_at = now();
end $$;

-- ================= 9. price rules: discount limit, price under cost, minimum margin =================
create table public.sales_price_rules (
  company_id uuid primary key references public.companies(id) on delete cascade,
  disc_limit numeric(5,2) check (disc_limit is null or disc_limit between 0 and 100),        -- a line's discount from the customer's price above this needs approval
  min_margin numeric(6,2) check (min_margin is null or min_margin between -100 and 100),     -- % of the net price
  margin_act text not null default 'warn' check (margin_act in ('warn','approve')),
  below_cost text not null default 'off' check (below_cost in ('off','warn','approve')),
  approvers text[] not null default array['owner','admin','finance'] check (approvers <@ array['owner','admin','finance'] and cardinality(approvers) > 0),
  updated_by uuid, updated_at timestamptz not null default now()
);
alter table public.items add column if not exists min_margin numeric(6,2) check (min_margin is null or min_margin between -100 and 100);
alter table public.sales_orders add column if not exists price_appr text check (price_appr in ('pending','approved','rejected')), add column if not exists price_issues jsonb,
  add column if not exists price_hash text, add column if not exists price_by uuid, add column if not exists price_dec_by uuid, add column if not exists price_dec_at timestamptz,
  add column if not exists price_note text;
create index if not exists sales_orders_price_pending on public.sales_orders(company_id) where price_appr = 'pending';
create table public.price_overrides (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  doc_kind text not null check (doc_kind in ('quote','order','invoice')), doc_id uuid not null, doc_no text, party_id uuid references public.parties(id) on delete set null,
  kind text not null check (kind in ('request','approval','rejection','role')), issues jsonb, note text check (length(note) <= 500),
  by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index price_overrides_co on public.price_overrides(company_id, at desc);

create or replace function public.price_rules_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare x jsonb := coalesce(p, '{}');
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'قواعد الخصم والهامش يضعها المالك أو المدير أو المدير المالي' using errcode = '42501'; end if;
  insert into public.sales_price_rules(company_id, disc_limit, min_margin, margin_act, below_cost, approvers, updated_by, updated_at)
  values (p_company, nullif(x->>'disc_limit', '')::numeric, nullif(x->>'min_margin', '')::numeric, coalesce(nullif(x->>'margin_act', ''), 'warn'), coalesce(nullif(x->>'below_cost', ''), 'off'),
          case when jsonb_typeof(x->'approvers') = 'array' and jsonb_array_length(x->'approvers') > 0 then array(select jsonb_array_elements_text(x->'approvers')) else array['owner','admin','finance'] end, (select auth.uid()), now())
  on conflict (company_id) do update set disc_limit = excluded.disc_limit, min_margin = excluded.min_margin, margin_act = excluded.margin_act, below_cost = excluded.below_cost,
    approvers = excluded.approvers, updated_by = excluded.updated_by, updated_at = now();
exception when check_violation then raise exception 'قيمة غير صحيحة في قواعد الخصم والهامش';
end $$;
-- an item's own minimum margin: set by those who set the rules (a direct edit of the item by others is refused)
create or replace function public.item_margin_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is not null and new.min_margin is distinct from old.min_margin and not coalesce(public.has_role(new.company_id, array['owner','admin','finance']), false) then
    raise exception 'الهامش الأدنى للصنف يضعه المالك أو المدير أو المدير المالي' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.item_margin_guard() from public, anon, authenticated;
create trigger items_margin_guard before update of min_margin on public.items for each row execute function public.item_margin_guard();
create or replace function public.item_min_margin_set(p_item uuid, p_pct numeric) returns void
language plpgsql security definer set search_path = public as $$
declare it public.items;
begin
  select * into it from public.items where id = p_item;
  if not found or not coalesce(public.has_role(it.company_id, array['owner','admin','finance']), false) then raise exception 'الهامش الأدنى للصنف يضعه المالك أو المدير أو المدير المالي' using errcode = '42501'; end if;
  if p_pct is not null and p_pct not between -100 and 100 then raise exception 'قيمة غير صحيحة في قواعد الخصم والهامش'; end if;
  update public.items set min_margin = round(p_pct, 2) where id = p_item;
end $$;
-- internal: the estimated unit cost of an item (standard cost when it uses one, else the average cost of stock)
create or replace function public.item_cost_est(p_item uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select case when i.cost_method = 'std' and i.std_cost is not null then i.std_cost when i.type = 'stock' then nullif((select s.avg_cost from public.stock_state(i.id) s), 0) else i.std_cost end
    from public.items i where i.id = p_item $$;
revoke all on function public.item_cost_est(uuid) from public, anon, authenticated;
-- internal: the lines against the rules. p_lines [{item, qty, net, add}] (net = unit price after discount, add = configuration).
-- The reference price is the customer's price (price list) + the configuration; costs never leave this function.
create or replace function public.price_issues_for(p_company uuid, p_party uuid, p_lines jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.sales_price_rules; l jsonb; i int := 0; it public.items; ref numeric; net numeric; ed numeric; cst numeric; mg numeric; outj jsonb := '[]'; mm numeric;
begin
  select * into r from public.sales_price_rules where company_id = p_company;
  if not found then return '[]'::jsonb; end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    select * into it from public.items where id = (l->>'item')::uuid and company_id = p_company;
    if found then
      net := coalesce((l->>'net')::numeric, 0);
      ref := coalesce((select (case when p_party is null then it.sale_price else (select public.list_price(p_party, it.id, coalesce((l->>'qty')::numeric, 1))) end)), it.sale_price, 0) + coalesce((l->>'add')::numeric, 0);
      if r.disc_limit is not null and ref > 0 then
        ed := round((1 - net / ref) * 100, 2);
        if ed > r.disc_limit then outj := outj || jsonb_build_object('i', i, 'item', it.id, 'code', it.code, 'name', it.name, 'kind', 'disc', 'act', 'approve', 'v', ed, 'lim', r.disc_limit); end if;
      end if;
      cst := case when r.below_cost <> 'off' or r.min_margin is not null or it.min_margin is not null then public.item_cost_est(it.id) end;
      if cst is not null and r.below_cost <> 'off' and net < cst then
        outj := outj || jsonb_build_object('i', i, 'item', it.id, 'code', it.code, 'name', it.name, 'kind', 'cost', 'act', r.below_cost);
      elsif cst is not null and coalesce(it.min_margin, r.min_margin) is not null and net > 0 then
        mm := coalesce(it.min_margin, r.min_margin); mg := round((net - cst) / net * 100, 1);
        if mg < mm then outj := outj || jsonb_build_object('i', i, 'item', it.id, 'code', it.code, 'name', it.name, 'kind', 'margin', 'act', r.margin_act, 'lim', mm); end if;
      end if;
    end if;
    i := i + 1;
  end loop;
  return outj;
end $$;
revoke all on function public.price_issues_for(uuid, uuid, jsonb) from public, anon, authenticated;
-- the form asks before saving (warnings shown to the salesperson; no cost figure is returned)
create or replace function public.price_check(p_company uuid, p_party uuid, p_lines jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.fin_can(p_company, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_party is not null and not exists(select 1 from public.parties where id = p_party and company_id = p_company) then raise exception 'العميل غير موجود'; end if;
  return public.price_issues_for(p_company, p_party, p_lines);
end $$;
create or replace function public.price_can_approve(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, coalesce((select r.approvers from public.sales_price_rules r where r.company_id = p_company), array['owner','admin','finance'])), false)
      or (coalesce(public.fin_can(p_company, 'sales'), false) and coalesce((select auth.uid()) = any((public.sales_cfg(p_company)).rep_managers), false)) $$;
revoke all on function public.price_can_approve(uuid) from public, anon, authenticated;
-- internal, after a quote or order is saved: its issues, and whether it waits for approval (an approval stays while the lines are the same)
create or replace function public.so_price_mark(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders; iss jsonb; h text;
begin
  select * into o from public.sales_orders where id = p_id;
  iss := public.price_issues_for(o.company_id, o.party_id, coalesce((select jsonb_agg(jsonb_build_object('item', l.item_id, 'qty', l.qty, 'net', l.net_price, 'add', l.cfg_add) order by l.id) from public.sales_order_lines l where l.order_id = p_id), '[]'));
  if not exists(select 1 from jsonb_array_elements(iss) e where e->>'act' = 'approve') then
    update public.sales_orders set price_appr = null, price_issues = nullif(iss, '[]'::jsonb), price_hash = null, price_by = (select auth.uid()) where id = p_id; return; end if;
  h := md5(coalesce((select string_agg(l.item_id || ':' || l.qty || ':' || l.net_price, ',' order by l.id) from public.sales_order_lines l where l.order_id = p_id), '') || iss::text);
  if o.price_appr = 'approved' and o.price_hash = h then update public.sales_orders set price_issues = iss where id = p_id; return; end if;
  update public.sales_orders set price_appr = 'pending', price_issues = iss, price_hash = h, price_by = (select auth.uid()), price_dec_by = null, price_dec_at = null, price_note = null where id = p_id;
  insert into public.price_overrides(company_id, doc_kind, doc_id, doc_no, party_id, kind, issues) values (o.company_id, o.kind, o.id, o.no, o.party_id, 'request', iss);
end $$;
revoke all on function public.so_price_mark(uuid) from public, anon, authenticated;
create or replace function public.price_gate(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a text;
begin
  select price_appr into a from public.sales_orders where id = p_id;
  if a = 'pending' then raise exception 'الخصم أو السعر في هذا المستند بانتظار اعتماد المدير'; end if;
  if a = 'rejected' then raise exception 'رفض المدير الخصم أو السعر: عدّل الأسعار ثم احفظ'; end if;
end $$;
revoke all on function public.price_gate(uuid) from public, anon, authenticated;
create or replace function public.so_price_decide(p_id uuid, p_ok boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders;
begin
  select * into o from public.sales_orders where id = p_id for update;
  if not found or not coalesce(public.price_can_approve(o.company_id), false) or not coalesce(public.branch_ok(o.company_id, o.branch_id), false) then
    raise exception 'يعتمد الخصم الاستثنائي المالك أو المدير أو المدير المالي أو مدير المبيعات' using errcode = '42501'; end if;
  if o.price_appr is distinct from 'pending' then raise exception 'لا يوجد طلب اعتماد على هذا المستند'; end if;
  if ((select auth.uid()) = o.price_by or (select auth.uid()) = o.created_by) and not coalesce(public.sole_owner_ok(o.company_id, array['owner','admin','finance']), false) then
    raise exception 'لا يعتمد من سعّر المستند خصمه: يعتمده مدير آخر'; end if;
  if not coalesce(p_ok, false) and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  update public.sales_orders set price_appr = case when p_ok then 'approved' else 'rejected' end, price_dec_by = (select auth.uid()), price_dec_at = now(),
    price_note = left(nullif(btrim(coalesce(p_note, '')), ''), 500) where id = p_id;
  insert into public.price_overrides(company_id, doc_kind, doc_id, doc_no, party_id, kind, issues, note)
  values (o.company_id, o.kind, o.id, o.no, o.party_id, case when p_ok then 'approval' else 'rejection' end, o.price_issues, left(nullif(btrim(coalesce(p_note, '')), ''), 500));
end $$;
-- the approver's inbox: documents waiting, in the branches he sees
create or replace function public.price_pending(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare bs uuid[];
begin
  if not coalesce(public.price_can_approve(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  bs := public.branch_scope(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kind', o.kind, 'no', o.no, 'date', o.date, 'party', p.name, 'total', o.total, 'issues', o.price_issues,
      'by', o.price_by, 'mine', o.price_by = (select auth.uid()) or o.created_by = (select auth.uid())) order by o.date, o.no)
    from public.sales_orders o join public.parties p on p.id = o.party_id
   where o.company_id = p_company and o.price_appr = 'pending' and (bs is null or coalesce(o.branch_id = any(bs), false))), '[]'::jsonb);
end $$;

-- a direct invoice (not from an order, not the till, not an opening balance) is checked when its transaction ends: outside the rules
-- only an approver posts it, and his pass is written down; the salesperson makes an order for approval instead
create or replace function public.price_inv_check() returns trigger
language plpgsql security definer set search_path = public as $$
declare v public.sales_invoices; iss jsonb;
begin
  if (select auth.uid()) is null or not exists(select 1 from public.sales_price_rules where company_id = new.company_id) then return null; end if;
  select * into v from public.sales_invoices where id = new.id;
  if not found or v.order_id is not null or v.pos_shift_id is not null or coalesce(v.is_opening, false) or v.status <> 'posted' then return null; end if;
  iss := public.price_issues_for(v.company_id, v.party_id, coalesce((select jsonb_agg(jsonb_build_object('item', l.item_id, 'qty', l.qty, 'net', case when l.qty > 0 then round(l.amount / l.qty, 4) else l.unit_price end) order by l.id)
           from public.sales_invoice_lines l where l.invoice_id = v.id), '[]'));
  if not exists(select 1 from jsonb_array_elements(iss) e where e->>'act' = 'approve') then return null; end if;
  if coalesce(public.price_can_approve(v.company_id), false) then
    insert into public.price_overrides(company_id, doc_kind, doc_id, doc_no, party_id, kind, issues, note) values (v.company_id, 'invoice', v.id, v.no, v.party_id, 'role', iss, 'ترحيل مباشر بصلاحية المعتمد');
    return null;
  end if;
  raise exception 'الخصم أو السعر في هذه الفاتورة خارج قواعد المنشأة: أنشئ أمر بيع ليعتمده المدير، أو يرحّلها من يملك الاعتماد';
end $$;
revoke all on function public.price_inv_check() from public, anon, authenticated;
create constraint trigger sales_invoices_price_chk after insert on public.sales_invoices deferrable initially deferred for each row execute function public.price_inv_check();

-- the quote / order save: a revision kept before a quote changes, the price rules after the lines
select public.c07_patch('public.sales_doc_save(uuid, jsonb)', array[
  $q$then raise exception 'لا يُعدَّل أمر بدأ تسليمه أو فوترته'; end if;$q$,
  $q$then raise exception 'لا يُعدَّل أمر بدأ تسليمه أو فوترته'; end if;
    if k = 'quote' then perform public.quote_rev_snap(sid, p_doc->>'rev_note'); end if;   -- 0323$q$,
  $q$perform public.so_fill_lines(sid, p_company, p_doc->'lines');$q$, $q$perform public.so_fill_lines(sid, p_company, p_doc->'lines');
  perform public.so_price_mark(sid);   -- 0323$q$]);
-- the order from a quote: only the chosen lines, with their section and configuration; not while a price waits for approval
select public.c07_patch('public.quote_convert(uuid)', array[
  $q$amount, vat, fx_price)$q$, $q$amount, vat, fx_price, section, config, cfg_add)$q$,
  $q$fx_price from public.sales_order_lines where order_id = p_id order by id;$q$, $q$fx_price, section, config, cfg_add from public.sales_order_lines where order_id = p_id and picked order by id;$q$,
  $q$perform public.credit_gate(o.company_id, o.party_id, nid);$q$, $q$perform public.price_gate(p_id);
  perform public.credit_gate(o.company_id, o.party_id, nid);$q$]);
select public.c07_patch('public.quote_to_order(uuid)', array[
  $q$amount, vat, fx_price)$q$, $q$amount, vat, fx_price, section, config, cfg_add)$q$,
  $q$fx_price from public.sales_order_lines where order_id = p_id order by id;$q$, $q$fx_price, section, config, cfg_add from public.sales_order_lines where order_id = p_id and picked order by id;$q$,
  $q$perform public.credit_gate(o.company_id, o.party_id, nid);$q$, $q$perform public.price_gate(p_id);
  perform public.credit_gate(o.company_id, o.party_id, nid);$q$]);
select public.c07_patch('public.quote_link_get(uuid)', array[
  $q$perform public.require_fin(o.company_id, 'sales');$q$, $q$perform public.require_fin(o.company_id, 'sales');
  perform public.price_gate(p_id);   -- 0323: not sent before a price outside the rules is approved$q$]);
select public.c07_patch('public.quote_respond(text, boolean, text, text)', array[
  $q$if o.status <> 'open' then raise exception 'تم الرد على هذا العرض'; end if;$q$, $q$if o.status <> 'open' then raise exception 'تم الرد على هذا العرض'; end if;
  if o.price_appr in ('pending','rejected') then raise exception 'العرض قيد المراجعة لدى الشركة — تواصل معها'; end if;$q$]);
select public.c07_patch('public.quote_view(text)', array[
  $q$'status', o.status,$q$, $q$'status', o.status, 'rev', o.rev, 'review', coalesce(o.price_appr in ('pending','rejected'), false),$q$,
  $q$'amount', l.amount) order by l.id)$q$, $q$'amount', l.amount, 'line', l.id, 'section', l.section, 'opt', l.opt, 'alt', l.alt, 'picked', l.picked, 'config', l.config) order by l.id)$q$]);
select public.c07_patch('public.delivery_post(uuid, jsonb)', array[
  $q$perform public.credit_gate(o.company_id, o.party_id, o.id);$q$, $q$perform public.price_gate(o.id);   -- 0323
  perform public.credit_gate(o.company_id, o.party_id, o.id);$q$]);
select public.c07_patch('public.order_invoice(uuid, jsonb)', array[
  $q$perform set_config('waad.credit_order', o.id::text, true);$q$, $q$perform public.price_gate(o.id);   -- 0323
  perform set_config('waad.credit_order', o.id::text, true);$q$]);

-- ================= RLS, guards, audit, grants =================
do $$
declare t text; r text;
begin
  for t, r in values
    ('party_contacts','case kind when ''customer'' then company_id in (select public.perm_cos(''sales'')) else company_id in (select public.perm_cos(''purch'')) end'),
    ('crm_rules','company_id in (select public.perm_cos(''sales'')) or company_id in (select public.role_cos(array[''owner'',''admin'']))'),
    ('sales_mailboxes','company_id in (select public.perm_cos(''sales'')) or company_id in (select public.role_cos(array[''owner'',''admin'']))'),
    ('sales_mailbox_secrets',''), ('sales_mail_seen',''),
    ('sales_mails','company_id in (select public.perm_cos(''sales''))'),
    ('sales_quote_revs','company_id in (select public.perm_cos(''sales'')) and order_id in (select x.id from public.sales_orders x)'),
    ('item_options','company_id in (select public.perm_cos(''sales'')) or company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''items''))'),
    ('backorder_notes','(company_id in (select public.perm_cos(''sales'')) or company_id in (select public.perm_cos(''stock''))) and order_id in (select x.id from public.sales_orders x)'),
    ('sales_price_rules','company_id in (select public.perm_cos(''sales'')) or company_id in (select public.role_cos(array[''owner'',''admin'',''finance'']))'),
    ('price_overrides','company_id in (select public.role_cos(array[''owner'',''admin'',''finance''])) or (company_id in (select public.perm_cos(''sales'')) and ((doc_kind = ''invoice'' and doc_id in (select x.id from public.sales_invoices x)) or (doc_kind <> ''invoice'' and doc_id in (select x.id from public.sales_orders x))))') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if r <> '' then
      execute format('create policy %I on public.%I for select using (%s)', t || '_r', t, r);
      execute format('grant select on public.%I to authenticated', t); end if;
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    if t not in ('sales_mail_seen','sales_mailbox_secrets','sales_mails') then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
-- a salesperson limited to his own customers (0310) sees only their contacts and mail
create policy rep_own on public.party_contacts as restrictive for select using (kind <> 'customer' or company_id not in (select public.rep_own_cos())
  or party_id in (select p.id from public.parties p where p.sales_rep_id in (select public.my_emp_ids())));
create policy rep_own on public.sales_mails as restrictive for select using (company_id not in (select public.rep_own_cos())
  or rep_emp in (select public.my_emp_ids()) or rep_user = (select auth.uid()));

do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('party_contact_save','customer_group_set','customer_groups',
      'crm_rules_set','crm_rescore','sales_mailbox_set','sales_mailbox_off','sales_mail_link','item_options_set','quote_reopen','quote_pick','backorder_list','backorder_note_set',
      'price_rules_set','price_check','so_price_decide','price_pending','item_min_margin_set') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('sales_mailboxes_due','sales_mailbox_result','sales_mail_skip','sales_mail_add',
      'crm_score_calc','party_cgroup_guard','crm_leads_score') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
revoke all on function public.quote_pick_public(text, bigint, boolean) from public;
grant execute on function public.quote_pick_public(text, bigint, boolean) to anon, authenticated;
drop function public.c07_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
