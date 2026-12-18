-- 0290: «خدمة العملاء» — the customer service department review (2026-12-18), after comparing with Zendesk, Freshdesk, Dynamics 365
-- Customer Service and Odoo Helpdesk. Built on the existing tickets (service_tickets 0157, mailbox/chat 0188, field service 0191, CSAT 0163);
-- nothing is shared with the IT service desk (it_* tables, 0225/0232/0237/0277).
--  1. working hours (cs_settings: days, hours, the company's public holidays) — cs_add_work / cs_work_secs
--  2. SLA policies (cs_sla_policies): response + resolution targets by priority, kind, category, customer, or a service contract;
--     the most specific wins; the clock stops while the ticket waits for the customer (paused_secs); without a policy the company's
--     old single response time (companies.support_sla_hours) stays the response target
--  3. escalation rules (cs_esc_rules): N minutes before/after a response or resolution target → notify the team lead / assignee / a person,
--     raise the priority, move to another team; each rule fires once per ticket (cs_run / job cs_sweep)
--  4. teams (cs_teams + cs_team_members) with routing (kind, category, language, region, product category, branch) and automatic assignment
--     (round robin or least load, skills first, a member's cap of open tickets)
--  5. knowledge base (cs_kb_articles, internal or public, Arabic + English) linked to tickets; a public help page per company
--     (#/hc/<32-hex>, anon cs_help_view / cs_help_article / cs_help_vote); suggested articles in the customer portal before a ticket is opened
--  6. canned replies and macros (cs_macros: text with {customer} {ticket} {subject} {agent} {company}, + status / priority)
--  7. categories and sub-categories with their own fields (cs_categories.fields), root causes on closing (cs_root_causes)
--  8. CSAT sent automatically when a ticket is resolved (shown in the portal), NPS (0–10) on the same link, follow-up of poor ratings
--  9. merge duplicates, parent / child tickets, problems (cs_problems CPR-NNNN) for recurring issues
-- 10. auto-close (waiting for the customer N days, resolved N days) and reopening (the customer answers within N days; reopen_count)
-- 11. RMA (cs_rma RMA-NNNN): receive the faulty unit, repair / replace / return, parts from stock (warranty: Dr 5130 / Cr 1300; billable:
--     on a repair invoice), replacement unit out of stock, supplier warranty claim
-- 12. service contracts and entitlements (cs_contracts SC-NNNN: tickets / hours / visits, own SLA) consumed by tickets, logged time, field visits
-- 13. the customer service dashboard (cs_dashboard)
-- 14. the register of complaints received through an authority (cs_reg_complaints RC-NNNN): reference, due date (the company's own figure:
--     Waad states no legal deadline), response, outcome
-- Not built (not free): call-centre telephony, WhatsApp / social inbox.

/* ================= 1. settings and working hours ================= */
create table if not exists public.cs_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  use_hours boolean not null default false,
  day_start time not null default '08:00', day_end time not null default '17:00',
  work_days int[] not null default '{0,1,2,3,4}',
  auto_close_waiting_days int default 7 check (auto_close_waiting_days is null or auto_close_waiting_days between 1 and 90),
  auto_close_resolved_days int default 3 check (auto_close_resolved_days is null or auto_close_resolved_days between 1 and 90),
  reopen_days int not null default 7 check (reopen_days between 0 and 90),
  csat_auto boolean not null default true,
  nps_on boolean not null default false,
  help_on boolean not null default false,
  help_key text unique check (help_key is null or help_key ~ '^[0-9a-f]{32}$'),
  help_title text check (help_title is null or length(help_title) <= 120),
  reg_due_days jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  constraint cs_settings_hours_check check (day_end > day_start and array_length(work_days, 1) between 1 and 7)
);

/* ================= 2. categories, root causes, teams ================= */
create table if not exists public.cs_categories (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  parent_id uuid references public.cs_categories(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 100),
  name_en text check (name_en is null or length(name_en) <= 100),
  kind text check (kind is null or kind in ('support','repair','maintenance','complaint','question')),
  priority text check (priority is null or priority in ('low','normal','high','urgent')),
  team_id uuid,
  fields jsonb not null default '[]'::jsonb check (jsonb_typeof(fields) = 'array' and jsonb_array_length(fields) <= 20),
  active boolean not null default true, sort int not null default 100,
  created_at timestamptz not null default now()
);
create index if not exists cs_categories_co on public.cs_categories(company_id);
create index if not exists cs_categories_parent on public.cs_categories(parent_id);

create table if not exists public.cs_root_causes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 100),
  name_en text check (name_en is null or length(name_en) <= 100),
  active boolean not null default true, created_at timestamptz not null default now(),
  unique (company_id, name)
);

create table if not exists public.cs_teams (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 100),
  name_en text check (name_en is null or length(name_en) <= 100),
  lead_emp uuid references public.employees(id) on delete set null,
  assign_mode text not null default 'round_robin' check (assign_mode in ('manual','round_robin','load')),
  kinds text[] not null default '{}', category_ids uuid[] not null default '{}', languages text[] not null default '{}',
  regions text[] not null default '{}', item_categories text[] not null default '{}',
  branch_id uuid references public.branches(id) on delete set null,
  sort int not null default 100, active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create index if not exists cs_teams_lead on public.cs_teams(lead_emp);
alter table public.cs_categories drop constraint if exists cs_categories_team_fk;
alter table public.cs_categories add constraint cs_categories_team_fk foreign key (team_id) references public.cs_teams(id) on delete set null;
create index if not exists cs_categories_team on public.cs_categories(team_id);

create table if not exists public.cs_team_members (
  team_id uuid not null references public.cs_teams(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  skills text[] not null default '{}',
  max_open int check (max_open is null or max_open between 1 and 1000),
  active boolean not null default true,
  last_assigned_at timestamptz,
  primary key (team_id, employee_id)
);
create index if not exists cs_team_members_emp on public.cs_team_members(employee_id);
create index if not exists cs_team_members_co on public.cs_team_members(company_id);

/* ================= 3. SLA policies, service contracts, problems ================= */
create table if not exists public.cs_sla_policies (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 100),
  priority text check (priority is null or priority in ('low','normal','high','urgent')),
  kind text check (kind is null or kind in ('support','repair','maintenance','complaint','question')),
  category_id uuid references public.cs_categories(id) on delete cascade,
  party_id uuid references public.parties(id) on delete cascade,
  response_hours numeric(8,2) not null check (response_hours > 0 and response_hours <= 2000),
  resolve_hours numeric(8,2) check (resolve_hours is null or (resolve_hours > 0 and resolve_hours <= 8760)),
  active boolean not null default true, created_at timestamptz not null default now()
);
create index if not exists cs_sla_co on public.cs_sla_policies(company_id);
create index if not exists cs_sla_cat on public.cs_sla_policies(category_id);
create index if not exists cs_sla_party on public.cs_sla_policies(party_id);

create table if not exists public.cs_contracts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  party_id uuid not null references public.parties(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 150),
  starts date not null, ends date,
  sla_policy_id uuid references public.cs_sla_policies(id) on delete set null,
  tickets_total int check (tickets_total is null or tickets_total between 1 and 100000),
  hours_total numeric(10,2) check (hours_total is null or hours_total > 0),
  visits_total int check (visits_total is null or visits_total between 1 and 100000),
  agreement_id uuid references public.agreements(id) on delete set null,
  status text not null default 'active' check (status in ('active','suspended','cancelled')),
  notes text check (notes is null or length(notes) <= 2000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no), check (ends is null or ends >= starts)
);
create index if not exists cs_contracts_party on public.cs_contracts(party_id);
create index if not exists cs_contracts_sla on public.cs_contracts(sla_policy_id);
create index if not exists cs_contracts_ag on public.cs_contracts(agreement_id);

create table if not exists public.cs_problems (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  description text check (description is null or length(description) <= 5000),
  status text not null default 'open' check (status in ('open','known_error','resolved')),
  workaround text check (workaround is null or length(workaround) <= 3000),
  resolution text check (resolution is null or length(resolution) <= 3000),
  root_cause_id uuid references public.cs_root_causes(id) on delete set null,
  owner_emp uuid references public.employees(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), resolved_at timestamptz,
  unique (company_id, no)
);
create index if not exists cs_problems_rc on public.cs_problems(root_cause_id);
create index if not exists cs_problems_owner on public.cs_problems(owner_emp);

/* ================= 4. the tickets gain their new fields ================= */
alter table public.service_tickets add column if not exists category_id uuid references public.cs_categories(id) on delete set null;
alter table public.service_tickets add column if not exists custom jsonb not null default '{}'::jsonb;
alter table public.service_tickets add column if not exists root_cause_id uuid references public.cs_root_causes(id) on delete set null;
alter table public.service_tickets add column if not exists team_id uuid references public.cs_teams(id) on delete set null;
alter table public.service_tickets add column if not exists language text not null default 'ar' check (language ~ '^[a-z]{2}$');
alter table public.service_tickets add column if not exists region text check (region is null or length(region) <= 60);
alter table public.service_tickets add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.service_tickets add column if not exists sla_policy_id uuid references public.cs_sla_policies(id) on delete set null;
alter table public.service_tickets add column if not exists response_due timestamptz;
alter table public.service_tickets add column if not exists resolve_due timestamptz;
alter table public.service_tickets add column if not exists paused_at timestamptz;
alter table public.service_tickets add column if not exists paused_secs numeric not null default 0;
alter table public.service_tickets add column if not exists contract_id uuid references public.cs_contracts(id) on delete set null;
alter table public.service_tickets add column if not exists parent_id uuid references public.service_tickets(id) on delete set null;
alter table public.service_tickets add column if not exists merged_into uuid references public.service_tickets(id) on delete set null;
alter table public.service_tickets add column if not exists problem_id uuid references public.cs_problems(id) on delete set null;
alter table public.service_tickets add column if not exists reopen_count int not null default 0;
alter table public.service_tickets add column if not exists reopened_at timestamptz;
alter table public.service_tickets add column if not exists closed_at timestamptz;
alter table public.service_tickets add column if not exists auto_closed boolean not null default false;
alter table public.service_tickets add column if not exists escalation_level int not null default 0;
alter table public.service_tickets add column if not exists escalated_at timestamptz;
alter table public.service_tickets add column if not exists time_spent_h numeric(10,2) not null default 0;
create index if not exists tickets_team on public.service_tickets(team_id);
create index if not exists tickets_cat on public.service_tickets(category_id);
create index if not exists tickets_rc on public.service_tickets(root_cause_id);
create index if not exists tickets_branch on public.service_tickets(branch_id);
create index if not exists tickets_sla on public.service_tickets(sla_policy_id);
create index if not exists tickets_contract on public.service_tickets(contract_id);
create index if not exists tickets_parent on public.service_tickets(parent_id);
create index if not exists tickets_merged on public.service_tickets(merged_into);
create index if not exists tickets_problem on public.service_tickets(problem_id);
create index if not exists tickets_created on public.service_tickets(company_id, created_at);
create index if not exists tickets_resolved on public.service_tickets(company_id, resolved_at);

/* ================= 5. knowledge base, macros, escalation rules, events ================= */
create table if not exists public.cs_kb_articles (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 200),
  title_en text check (title_en is null or length(title_en) <= 200),
  body text not null check (length(btrim(body)) between 3 and 20000),
  body_en text check (body_en is null or length(body_en) <= 20000),
  audience text not null default 'internal' check (audience in ('internal','public')),
  category_id uuid references public.cs_categories(id) on delete set null,
  tags text[] not null default '{}',
  status text not null default 'draft' check (status in ('draft','published','archived')),
  views int not null default 0, helpful_yes int not null default 0, helpful_no int not null default 0,
  created_by uuid default auth.uid(), updated_by uuid default auth.uid(),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists cs_kb_co on public.cs_kb_articles(company_id, status, audience);
create index if not exists cs_kb_cat on public.cs_kb_articles(category_id);

create table if not exists public.cs_ticket_articles (
  ticket_id uuid not null references public.service_tickets(id) on delete cascade,
  article_id uuid not null references public.cs_kb_articles(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  by_user uuid default auth.uid(), at timestamptz not null default now(),
  primary key (ticket_id, article_id)
);
create index if not exists cs_ta_article on public.cs_ticket_articles(article_id);
create index if not exists cs_ta_co on public.cs_ticket_articles(company_id);

create table if not exists public.cs_macros (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 100),
  body text not null check (length(btrim(body)) between 2 and 5000),
  internal boolean not null default false,
  set_status text check (set_status is null or set_status in ('open','waiting','resolved','closed')),
  set_priority text check (set_priority is null or set_priority in ('low','normal','high','urgent')),
  team_id uuid references public.cs_teams(id) on delete cascade,
  active boolean not null default true, uses int not null default 0,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists cs_macros_co on public.cs_macros(company_id);
create index if not exists cs_macros_team on public.cs_macros(team_id);

create table if not exists public.cs_esc_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 100),
  metric text not null default 'resolve' check (metric in ('response','resolve')),
  offset_min int not null default 0 check (offset_min between -10080 and 10080),
  priority text check (priority is null or priority in ('low','normal','high','urgent')),
  team_id uuid references public.cs_teams(id) on delete cascade,
  notify text not null default 'lead' check (notify in ('lead','assignee','person','none')),
  notify_emp uuid references public.employees(id) on delete set null,
  raise_priority boolean not null default false,
  to_team uuid references public.cs_teams(id) on delete set null,
  active boolean not null default true, sort int not null default 100,
  created_at timestamptz not null default now()
);
create index if not exists cs_esc_co on public.cs_esc_rules(company_id);
create index if not exists cs_esc_team on public.cs_esc_rules(team_id);
create index if not exists cs_esc_to on public.cs_esc_rules(to_team);
create index if not exists cs_esc_emp on public.cs_esc_rules(notify_emp);

create table if not exists public.cs_ticket_events (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.service_tickets(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('created','assigned','team','status','priority','reopened','escalated','auto_closed','merged','linked','problem','macro','article','rma','time','csat')),
  detail text check (detail is null or length(detail) <= 500),
  rule_id uuid references public.cs_esc_rules(id) on delete set null,
  target_emp uuid references public.employees(id) on delete set null,
  by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index if not exists cs_ev_ticket on public.cs_ticket_events(ticket_id, at);
create index if not exists cs_ev_co on public.cs_ticket_events(company_id, kind, at);
create index if not exists cs_ev_rule on public.cs_ticket_events(rule_id);
create index if not exists cs_ev_target on public.cs_ticket_events(target_emp);

/* ================= 6. RMA, contract usage, regulatory complaints ================= */
create table if not exists public.cs_rma (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  ticket_id uuid references public.service_tickets(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  item_id uuid references public.items(id) on delete set null,
  serial text check (serial is null or length(serial) <= 100),
  qty numeric(12,3) not null default 1 check (qty > 0),
  in_warranty boolean not null default false,
  kind text not null default 'repair' check (kind in ('repair','replace','refund','inspect')),
  status text not null default 'requested' check (status in ('requested','received','in_repair','repaired','replaced','returned','rejected','closed')),
  fault text check (fault is null or length(fault) <= 3000),
  condition text check (condition is null or length(condition) <= 1000),
  diagnosis text check (diagnosis is null or length(diagnosis) <= 3000),
  resolution text check (resolution is null or length(resolution) <= 3000),
  warehouse_id uuid references public.warehouses(id) on delete set null,
  branch_id uuid references public.branches(id) on delete set null,
  received_at timestamptz, repaired_at timestamptz, returned_at timestamptz,
  replacement_item_id uuid references public.items(id) on delete set null,
  replacement_serial text check (replacement_serial is null or length(replacement_serial) <= 100),
  replacement_ref uuid,
  supplier_id uuid references public.parties(id) on delete set null,
  vendor_claim text not null default 'none' check (vendor_claim in ('none','draft','sent','accepted','rejected','credited')),
  vendor_ref text check (vendor_ref is null or length(vendor_ref) <= 100),
  vendor_amount numeric(14,2) check (vendor_amount is null or vendor_amount >= 0),
  vendor_note text check (vendor_note is null or length(vendor_note) <= 1000),
  labor_charge numeric(14,2) not null default 0 check (labor_charge >= 0),
  invoice_id uuid references public.sales_invoices(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists cs_rma_co on public.cs_rma(company_id, status);
create index if not exists cs_rma_ticket on public.cs_rma(ticket_id);
create index if not exists cs_rma_party on public.cs_rma(party_id);
create index if not exists cs_rma_item on public.cs_rma(item_id);
create index if not exists cs_rma_wh on public.cs_rma(warehouse_id);
create index if not exists cs_rma_branch on public.cs_rma(branch_id);
create index if not exists cs_rma_repl on public.cs_rma(replacement_item_id);
create index if not exists cs_rma_sup on public.cs_rma(supplier_id);
create index if not exists cs_rma_inv on public.cs_rma(invoice_id);

create table if not exists public.cs_rma_parts (
  id uuid primary key default gen_random_uuid(),
  rma_id uuid not null references public.cs_rma(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete restrict,
  warehouse_id uuid references public.warehouses(id) on delete set null,
  qty numeric(12,3) not null check (qty > 0),
  billable boolean not null default false,
  price numeric(14,2) check (price is null or price >= 0),
  cost numeric(14,2),
  ref uuid,
  invoiced boolean not null default false,
  by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index if not exists cs_rma_parts_rma on public.cs_rma_parts(rma_id);
create index if not exists cs_rma_parts_item on public.cs_rma_parts(item_id);
create index if not exists cs_rma_parts_wh on public.cs_rma_parts(warehouse_id);
create index if not exists cs_rma_parts_co on public.cs_rma_parts(company_id);

create table if not exists public.cs_contract_usage (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.cs_contracts(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  ticket_id uuid references public.service_tickets(id) on delete set null,
  field_job_id uuid references public.field_jobs(id) on delete set null,
  kind text not null check (kind in ('ticket','hours','visit')),
  qty numeric(10,2) not null check (qty > 0),
  note text check (note is null or length(note) <= 300),
  by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index if not exists cs_cu_contract on public.cs_contract_usage(contract_id);
create index if not exists cs_cu_ticket on public.cs_contract_usage(ticket_id);
create index if not exists cs_cu_job on public.cs_contract_usage(field_job_id);
create index if not exists cs_cu_co on public.cs_contract_usage(company_id);
create unique index if not exists cs_cu_ticket_once on public.cs_contract_usage(ticket_id) where kind = 'ticket';
create unique index if not exists cs_cu_job_once on public.cs_contract_usage(field_job_id) where kind = 'visit';

create table if not exists public.cs_reg_complaints (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  authority text not null check (authority in ('moc','sama','cst','sfda','tga','other')),
  authority_name text check (authority_name is null or length(authority_name) <= 120),
  authority_ref text check (authority_ref is null or length(authority_ref) <= 100),
  ticket_id uuid references public.service_tickets(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  complainant text check (complainant is null or length(complainant) <= 150),
  received_on date not null,
  due_on date,
  responded_on date,
  status text not null default 'open' check (status in ('open','responded','closed')),
  outcome text not null default 'pending' check (outcome in ('pending','accepted','rejected','settled','withdrawn')),
  compensation numeric(14,2) check (compensation is null or compensation >= 0),
  summary text not null check (length(btrim(summary)) between 3 and 5000),
  response text check (response is null or length(response) <= 5000),
  owner_emp uuid references public.employees(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, no), check (due_on is null or due_on >= received_on)
);
create index if not exists cs_reg_ticket on public.cs_reg_complaints(ticket_id);
create index if not exists cs_reg_party on public.cs_reg_complaints(party_id);
create index if not exists cs_reg_owner on public.cs_reg_complaints(owner_emp);
create index if not exists cs_reg_due on public.cs_reg_complaints(company_id, status, due_on);

/* ================= 7. CSAT: NPS and follow-up of poor ratings ================= */
alter table public.csat_requests add column if not exists nps int check (nps is null or nps between 0 and 10);
alter table public.csat_requests add column if not exists nps_at timestamptz;
alter table public.csat_requests add column if not exists auto boolean not null default false;
alter table public.csat_requests add column if not exists followup_note text check (followup_note is null or length(followup_note) <= 1000);
alter table public.csat_requests add column if not exists followup_at timestamptz;
alter table public.csat_requests add column if not exists followup_by uuid;
create index if not exists csat_ref on public.csat_requests(ref_id);

/* ================= 8. who works customer service ================= */
-- an agent: anyone with «sales» (as before), or a live member who is in an active support team (the sales department must be on)
create or replace function public.cs_agent(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.fin_can(p_company, 'sales') or (public.aal_ok() and public.module_on(p_company, 'sales') and exists(
    select 1 from public.cs_team_members tm join public.members m on m.company_id = tm.company_id and m.employee_id = tm.employee_id
     where tm.company_id = p_company and tm.active and m.user_id = (select auth.uid()) and public.member_live(m.employee_id, m.role)))
$$;
-- the same as sets, for the policies (0219)
create or replace function public.cs_my_team_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select tm.team_id from public.cs_team_members tm join public.members m on m.company_id = tm.company_id and m.employee_id = tm.employee_id
   where tm.active and m.user_id = (select auth.uid()) and public.member_live(m.employee_id, m.role) and public.aal_ok() and public.module_on(tm.company_id, 'sales')
$$;
create or replace function public.cs_agent_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select c from public.perm_cos('sales') c
  union select t.company_id from public.cs_teams t where t.id in (select public.cs_my_team_ids())
$$;
-- one ticket: «sales», its assignee, or a member of its team
create or replace function public.cs_can_ticket(p_ticket uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select public.fin_can(t.company_id, 'sales') or coalesce(t.assigned_to = public.my_employee(t.company_id), false)
      or (t.team_id is not null and t.team_id in (select public.cs_my_team_ids()))
     from public.service_tickets t where t.id = p_ticket), false)
$$;

-- working hours: add hours to a moment / the working seconds between two moments (Riyadh time, the company's days and public holidays)
create or replace function public.cs_add_work(p_company uuid, p_start timestamptz, p_hours numeric) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare st public.cs_settings; t timestamp := p_start at time zone 'Asia/Riyadh'; d date; ws timestamp; we timestamp; secs numeric := p_hours * 3600; av numeric; n int := 0;
begin
  if p_start is null or p_hours is null then return null; end if;
  select * into st from public.cs_settings where company_id = p_company;
  if not found or not st.use_hours then return p_start + make_interval(secs => p_hours * 3600); end if;
  loop
    n := n + 1; exit when n > 800;
    d := t::date;
    if extract(dow from d)::int = any(st.work_days) and not exists(select 1 from public.holidays h where h.company_id = p_company and h.day = d) then
      ws := d + st.day_start; we := d + st.day_end;
      if t < ws then t := ws; end if;
      if t < we then
        av := extract(epoch from we - t);
        if av >= secs then return (t + make_interval(secs => secs)) at time zone 'Asia/Riyadh'; end if;
        secs := secs - av;
      end if;
    end if;
    t := (d + 1)::timestamp;
  end loop;
  return p_start + make_interval(secs => p_hours * 3600);
end $$;
create or replace function public.cs_work_secs(p_company uuid, p_a timestamptz, p_b timestamptz) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare st public.cs_settings; a timestamp; b timestamp; d date; ws timestamp; we timestamp; s numeric := 0; n int := 0;
begin
  if p_a is null or p_b is null or p_b <= p_a then return 0; end if;
  select * into st from public.cs_settings where company_id = p_company;
  if not found or not st.use_hours then return extract(epoch from p_b - p_a); end if;
  a := p_a at time zone 'Asia/Riyadh'; b := p_b at time zone 'Asia/Riyadh'; d := a::date;
  while d <= b::date loop
    n := n + 1; exit when n > 800;
    if extract(dow from d)::int = any(st.work_days) and not exists(select 1 from public.holidays h where h.company_id = p_company and h.day = d) then
      ws := greatest(d + st.day_start, a); we := least(d + st.day_end, b);
      if we > ws then s := s + extract(epoch from we - ws); end if;
    end if;
    d := d + 1;
  end loop;
  return s;
end $$;

-- pure: a reply template with {name} variables
create or replace function public.cs_render(p_body text, p_vars jsonb) returns text
language plpgsql immutable set search_path = public as $$
declare k text; v text; r text := coalesce(p_body, '');
begin
  for k, v in select key, value from jsonb_each_text(coalesce(p_vars, '{}'::jsonb)) loop r := replace(r, '{' || k || '}', coalesce(v, '')); end loop;
  return r;
end $$;
-- pure: Arabic search folding (أ إ آ → ا, ة → ه, ى → ي, no tatweel), lower case
create or replace function public.cs_norm(p text) returns text language sql immutable set search_path = public as $$
  select translate(lower(coalesce(p, '')), chr(1571) || chr(1573) || chr(1570) || chr(1577) || chr(1609) || chr(1600), chr(1575) || chr(1575) || chr(1575) || chr(1607) || chr(1610))
$$;

/* ================= 9. SLA, routing and assignment on every ticket (any channel: staff, portal, e-mail, chat) ================= */
create or replace function public.cs_sla_calc(t public.service_tickets) returns public.service_tickets
language plpgsql stable security definer set search_path = public as $$
declare pol public.cs_sla_policies; rh numeric; sh numeric; par uuid;
begin
  select p.* into pol from public.cs_sla_policies p join public.cs_contracts c on c.sla_policy_id = p.id
   where c.id = t.contract_id and c.status = 'active' and p.active;
  if not found then
    select parent_id into par from public.cs_categories where id = t.category_id;
    select p.* into pol from public.cs_sla_policies p where p.company_id = t.company_id and p.active
       and (p.priority is null or p.priority = t.priority) and (p.kind is null or p.kind = t.kind)
       and (p.category_id is null or p.category_id = t.category_id or p.category_id = par)
       and (p.party_id is null or p.party_id = t.party_id)
     order by (p.party_id is not null) desc, (p.category_id = t.category_id) desc nulls last, (p.category_id is not null) desc,
              (p.kind is not null) desc, (p.priority is not null) desc, p.created_at limit 1;
  end if;
  if pol.id is not null then t.sla_policy_id := pol.id; rh := pol.response_hours; sh := pol.resolve_hours;
  else t.sla_policy_id := null; rh := (select support_sla_hours from public.companies where id = t.company_id); sh := null; end if;
  t.response_due := case when rh is not null then public.cs_add_work(t.company_id, t.created_at, rh) end;
  t.resolve_due := case when sh is not null then public.cs_add_work(t.company_id, t.created_at, sh + coalesce(t.paused_secs, 0) / 3600.0) end;
  return t;
end $$;

create or replace function public.cs_route_team(t public.service_tickets) returns uuid
language sql stable security definer set search_path = public as $$
  select tm.id from public.cs_teams tm
   where tm.company_id = t.company_id and tm.active
     and (cardinality(tm.kinds) = 0 or t.kind = any(tm.kinds))
     and (cardinality(tm.category_ids) = 0 or t.category_id = any(tm.category_ids) or (select c.parent_id from public.cs_categories c where c.id = t.category_id) = any(tm.category_ids))
     and (cardinality(tm.languages) = 0 or t.language = any(tm.languages))
     and (cardinality(tm.regions) = 0 or t.region = any(tm.regions))
     and (cardinality(tm.item_categories) = 0 or (select i.category from public.items i where i.id = t.item_id) = any(tm.item_categories))
     and (tm.branch_id is null or t.branch_id is null or tm.branch_id = t.branch_id)
   order by (cardinality(tm.kinds) > 0)::int + (cardinality(tm.category_ids) > 0)::int + (cardinality(tm.languages) > 0)::int
          + (cardinality(tm.regions) > 0)::int + (cardinality(tm.item_categories) > 0)::int + (tm.branch_id is not null)::int desc, tm.sort, tm.created_at
   limit 1
$$;

-- the member who gets the ticket: skills that match first, then (least load | longest since the last ticket); a member at his cap is skipped
create or replace function public.cs_pick_agent(t public.service_tickets) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare tm public.cs_teams; tags text[]; v uuid;
begin
  select * into tm from public.cs_teams where id = t.team_id;
  if not found or tm.assign_mode = 'manual' then return null; end if;
  tags := array_remove(array[t.language, t.kind, (select c.name from public.cs_categories c where c.id = t.category_id),
            (select p.name from public.cs_categories c join public.cs_categories p on p.id = c.parent_id where c.id = t.category_id),
            (select i.category from public.items i where i.id = t.item_id)], null);
  select m.employee_id into v from public.cs_team_members m join public.employees e on e.id = m.employee_id
    cross join lateral (select count(*) n from public.service_tickets x where x.assigned_to = m.employee_id and x.status in ('new','open','waiting')) ld
   where m.team_id = tm.id and m.active and (e.end_date is null or e.end_date >= public.riyadh_today())
     and (m.max_open is null or ld.n < m.max_open)
   order by (cardinality(m.skills) > 0 and m.skills && tags) desc, case when tm.assign_mode = 'load' then ld.n else 0 end,
            m.last_assigned_at nulls first, m.employee_id
   limit 1;
  return v;
end $$;

create or replace function public.cs_ticket_biu() returns trigger
language plpgsql security definer set search_path = public as $$
declare cat public.cs_categories; recalc boolean := false; e uuid; tco uuid;
begin
  new.custom := coalesce(new.custom, '{}'::jsonb); new.language := coalesce(nullif(new.language, ''), 'ar');
  if new.category_id is not null and (tg_op = 'INSERT' or new.category_id is distinct from old.category_id) then
    select * into cat from public.cs_categories where id = new.category_id and company_id = new.company_id;
    if not found then raise exception 'الفئة غير موجودة'; end if;
  end if;
  if new.team_id is not null and (tg_op = 'INSERT' or new.team_id is distinct from old.team_id) then
    select company_id into tco from public.cs_teams where id = new.team_id;
    if tco is distinct from new.company_id then raise exception 'الفريق غير موجود'; end if;
  end if;
  if tg_op = 'INSERT' then
    if new.region is null and new.party_id is not null then select nullif(btrim(p.city), '') into new.region from public.parties p where p.id = new.party_id; end if;
    if cat.id is not null then
      if cat.kind is not null and new.kind = 'support' then new.kind := cat.kind; end if;
      if cat.priority is not null and new.priority = 'normal' then new.priority := cat.priority; end if;
      if new.team_id is null then new.team_id := coalesce(cat.team_id, (select p.team_id from public.cs_categories p where p.id = cat.parent_id)); end if;
    end if;
    if new.contract_id is null and new.party_id is not null then
      select c.id into new.contract_id from public.cs_contracts c where c.company_id = new.company_id and c.party_id = new.party_id and c.status = 'active'
         and public.riyadh_today() between c.starts and coalesce(c.ends, 'infinity'::date) order by c.starts desc limit 1;
    end if;
    if new.team_id is null then new.team_id := public.cs_route_team(new); end if;
    recalc := true;
  else
    if old.status in ('resolved','closed') and new.status in ('new','open','waiting') then
      new.reopen_count := old.reopen_count + 1; new.reopened_at := now(); new.resolved_at := null; new.auto_closed := false;
    end if;
    if new.status = 'waiting' and old.status <> 'waiting' then new.paused_at := now(); end if;
    if old.status = 'waiting' and new.status <> 'waiting' then
      if old.paused_at is not null then new.paused_secs := coalesce(old.paused_secs, 0) + public.cs_work_secs(new.company_id, old.paused_at, now()); end if;
      new.paused_at := null; recalc := true;
    end if;
    if new.priority is distinct from old.priority or new.kind is distinct from old.kind or new.category_id is distinct from old.category_id
       or new.party_id is distinct from old.party_id or new.contract_id is distinct from old.contract_id
       or coalesce(current_setting('waad.cs_recalc', true), '') = '1' then recalc := true; end if;
  end if;
  if new.status in ('resolved','closed') then new.resolved_at := coalesce(new.resolved_at, now()); new.paused_at := null; end if;
  if new.status = 'closed' then new.closed_at := coalesce(new.closed_at, now()); else new.closed_at := null; end if;
  if new.team_id is not null and new.assigned_to is null and new.status not in ('resolved','closed')
     and (tg_op = 'INSERT' or new.team_id is distinct from old.team_id) then
    e := public.cs_pick_agent(new);
    if e is not null then
      new.assigned_to := e;
      update public.cs_team_members set last_assigned_at = now() where team_id = new.team_id and employee_id = e;
    end if;
  end if;
  if recalc and new.status not in ('resolved','closed') then new := public.cs_sla_calc(new); end if;
  return new;
end $$;
drop trigger if exists cs_ticket_biu on public.service_tickets;
create trigger cs_ticket_biu before insert or update on public.service_tickets for each row execute function public.cs_ticket_biu();

-- after: the history, the automatic CSAT, the contract's ticket, the children of a resolved parent
create or replace function public.cs_ticket_aiu() returns trigger
language plpgsql security definer set search_path = public as $$
declare st public.cs_settings;
begin
  if tg_op = 'INSERT' then
    insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (new.id, new.company_id, 'created', new.source);
    if new.assigned_to is not null then
      insert into public.cs_ticket_events(ticket_id, company_id, kind, target_emp, detail) values (new.id, new.company_id, 'assigned', new.assigned_to,
        (select e.full_name from public.employees e where e.id = new.assigned_to));
    end if;
    return null;
  end if;
  if new.assigned_to is distinct from old.assigned_to then
    insert into public.cs_ticket_events(ticket_id, company_id, kind, target_emp, detail) values (new.id, new.company_id, 'assigned', new.assigned_to,
      (select e.full_name from public.employees e where e.id = new.assigned_to));
  end if;
  if new.team_id is distinct from old.team_id then
    insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (new.id, new.company_id, 'team', (select t.name from public.cs_teams t where t.id = new.team_id));
  end if;
  if new.priority is distinct from old.priority then
    insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (new.id, new.company_id, 'priority', old.priority || '→' || new.priority);
  end if;
  if new.status is distinct from old.status then
    insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (new.id, new.company_id,
      case when old.status in ('resolved','closed') and new.status in ('new','open','waiting') then 'reopened' else 'status' end, old.status || '→' || new.status);
  end if;
  if new.status = 'resolved' and old.status not in ('resolved','closed') and new.merged_into is null then
    select * into st from public.cs_settings where company_id = new.company_id;
    if coalesce(st.csat_auto, true) and (new.party_id is not null or new.from_email is not null)
       and not exists(select 1 from public.csat_requests r where r.ref_kind = 'ticket' and r.ref_id = new.id) then
      insert into public.csat_requests(company_id, token, party_id, ref_kind, ref_id, ref_label, auto, created_by)
      values (new.company_id, replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''), new.party_id, 'ticket', new.id, left(new.no || ' · ' || new.subject, 120), true, null);
      insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (new.id, new.company_id, 'csat', 'auto');
    end if;
    update public.service_tickets set status = 'resolved', resolution = coalesce(resolution, left('حُلّت مع التذكرة ' || new.no || coalesce(': ' || new.resolution, ''), 3000)), updated_at = now()
     where parent_id = new.id and status in ('new','open','waiting');
  end if;
  if new.status in ('resolved','closed') and old.status not in ('resolved','closed') and new.contract_id is not null and new.merged_into is null then
    insert into public.cs_contract_usage(contract_id, company_id, ticket_id, kind, qty, note, by_user) values (new.contract_id, new.company_id, new.id, 'ticket', 1, new.no, null)
    on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists cs_ticket_aiu on public.service_tickets;
create trigger cs_ticket_aiu after insert or update on public.service_tickets for each row execute function public.cs_ticket_aiu();

-- a customer's message on a ticket waiting for him starts the clock again
create or replace function public.cs_note_customer() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.side = 'customer' then
    update public.service_tickets set status = 'open', updated_at = now() where id = new.ticket_id and status = 'waiting';
  end if;
  return null;
end $$;
drop trigger if exists cs_note_customer on public.ticket_notes;
create trigger cs_note_customer after insert on public.ticket_notes for each row execute function public.cs_note_customer();

-- a field visit done on a ticket under a service contract uses one of its visits
create or replace function public.cs_field_visit() returns trigger
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  if new.status = 'done' and old.status is distinct from 'done' and new.ticket_id is not null then
    select contract_id into c from public.service_tickets where id = new.ticket_id;
    if c is not null then
      insert into public.cs_contract_usage(contract_id, company_id, ticket_id, field_job_id, kind, qty, note, by_user)
      values (c, new.company_id, new.ticket_id, new.id, 'visit', 1, new.no, null) on conflict do nothing;
    end if;
  end if;
  return null;
end $$;
drop trigger if exists cs_field_visit on public.field_jobs;
create trigger cs_field_visit after update of status on public.field_jobs for each row execute function public.cs_field_visit();

/* ================= 10. read rules (sets, 0219); every write goes through a function ================= */
alter table public.cs_settings enable row level security;
alter table public.cs_categories enable row level security;
alter table public.cs_root_causes enable row level security;
alter table public.cs_teams enable row level security;
alter table public.cs_team_members enable row level security;
alter table public.cs_sla_policies enable row level security;
alter table public.cs_contracts enable row level security;
alter table public.cs_problems enable row level security;
alter table public.cs_kb_articles enable row level security;
alter table public.cs_ticket_articles enable row level security;
alter table public.cs_macros enable row level security;
alter table public.cs_esc_rules enable row level security;
alter table public.cs_ticket_events enable row level security;
alter table public.cs_rma enable row level security;
alter table public.cs_rma_parts enable row level security;
alter table public.cs_contract_usage enable row level security;
alter table public.cs_reg_complaints enable row level security;
revoke all on public.cs_settings, public.cs_categories, public.cs_root_causes, public.cs_teams, public.cs_team_members, public.cs_sla_policies, public.cs_contracts,
  public.cs_problems, public.cs_kb_articles, public.cs_ticket_articles, public.cs_macros, public.cs_esc_rules, public.cs_ticket_events, public.cs_rma, public.cs_rma_parts,
  public.cs_contract_usage, public.cs_reg_complaints from anon, authenticated;
grant select on public.cs_settings, public.cs_categories, public.cs_root_causes, public.cs_teams, public.cs_team_members, public.cs_sla_policies, public.cs_contracts,
  public.cs_problems, public.cs_kb_articles, public.cs_ticket_articles, public.cs_macros, public.cs_esc_rules, public.cs_ticket_events, public.cs_rma, public.cs_rma_parts,
  public.cs_contract_usage, public.cs_reg_complaints to authenticated;
do $$
declare tb text;
begin
  foreach tb in array array['cs_categories','cs_root_causes','cs_teams','cs_team_members','cs_sla_policies','cs_contracts','cs_problems','cs_kb_articles','cs_macros','cs_esc_rules','cs_contract_usage'] loop
    execute format('drop policy if exists cs_read on public.%I', tb);
    execute format('create policy cs_read on public.%I for select using (company_id in (select public.cs_agent_cos()))', tb);
  end loop;
end $$;
drop policy if exists cs_read on public.cs_settings;
create policy cs_read on public.cs_settings for select using (company_id in (select public.cs_agent_cos()));
drop policy if exists cs_read on public.cs_reg_complaints;
create policy cs_read on public.cs_reg_complaints for select using (company_id in (select public.perm_cos('sales')));
drop policy if exists cs_read on public.cs_rma;
create policy cs_read on public.cs_rma for select using (company_id in (select public.cs_agent_cos()) or company_id in (select public.perm_cos('stock')));
drop policy if exists cs_branch on public.cs_rma;
create policy cs_branch on public.cs_rma as restrictive for select using (branch_id is null or company_id in (select public.unscoped_cos()) or public.branch_ok(company_id, branch_id));
drop policy if exists cs_read on public.cs_rma_parts;
create policy cs_read on public.cs_rma_parts for select using (rma_id in (select id from public.cs_rma));
-- the tickets: «sales», the assignee, and now the members of the ticket's team; a ticket of a branch only for that branch
drop policy if exists tickets_read on public.service_tickets;
create policy tickets_read on public.service_tickets for select using (company_id in (select public.perm_cos('sales')) or assigned_to in (select public.my_emp_ids())
  or team_id in (select public.cs_my_team_ids()));
drop policy if exists cs_branch on public.service_tickets;
create policy cs_branch on public.service_tickets as restrictive for select using (branch_id is null or company_id in (select public.unscoped_cos()) or public.branch_ok(company_id, branch_id));
drop policy if exists tnotes_read on public.ticket_notes;
create policy tnotes_read on public.ticket_notes for select using (ticket_id in (select id from public.service_tickets));
drop policy if exists cs_read on public.cs_ticket_events;
create policy cs_read on public.cs_ticket_events for select using (ticket_id in (select id from public.service_tickets));
drop policy if exists cs_read on public.cs_ticket_articles;
create policy cs_read on public.cs_ticket_articles for select using (ticket_id in (select id from public.service_tickets));
-- agents who are not in «sales» see the name and contact of the customers of their own tickets only (no other customer data)
create or replace function public.cs_ticket_parties(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.cs_agent(p_company) then return null; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'phone', p.phone, 'email', p.email)), '[]'::jsonb) from public.parties p
           where p.company_id = p_company and p.id in (select t.party_id from public.service_tickets t where t.company_id = p_company and t.party_id is not null and public.cs_can_ticket(t.id)));
end $$;

/* ================= 11. settings and the setup screens ================= */
-- the names of the company's staff, for assigning tickets and building teams (names only; agents may not read the employees table)
create or replace function public.cs_people(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.cs_agent(p_company) then return null; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'name_en', e.full_name_en, 'branch', e.branch_id) order by e.full_name), '[]'::jsonb)
            from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today()));
end $$;
create or replace function public.cs_me(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if not public.is_member(p_company) or not public.cs_agent(p_company) then return null; end if;
  return jsonb_build_object('agent', true, 'admin', public.fin_can(p_company, 'sales'), 'emp', me,
    'teams', coalesce((select jsonb_agg(t.id) from public.cs_teams t where t.company_id = p_company and t.id in (select public.cs_my_team_ids())), '[]'::jsonb),
    'lead', exists(select 1 from public.cs_teams t where t.company_id = p_company and coalesce(t.lead_emp = me, false)));
end $$;

create or replace function public.cs_settings_set(p_company uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare wd int[]; rd jsonb := coalesce(p_doc->'reg_due_days', '{}'::jsonb); k text; v text;
begin
  perform public.require_fin(p_company, 'sales');
  select coalesce(array_agg(distinct x::int order by x::int), '{}') into wd from jsonb_array_elements_text(coalesce(p_doc->'work_days', '[0,1,2,3,4]'::jsonb)) x where x ~ '^[0-6]$';
  if cardinality(wd) = 0 then raise exception 'اختر يوم عمل واحدا على الأقل'; end if;
  if jsonb_typeof(rd) <> 'object' then raise exception 'مهل الجهات غير صحيحة'; end if;
  for k, v in select key, value from jsonb_each_text(rd) loop
    if k not in ('moc','sama','cst','sfda','tga','other') or v !~ '^\d{1,3}$' or v::int not between 1 and 365 then raise exception 'مهلة الرد لكل جهة من 1 إلى 365 يوما'; end if;
  end loop;
  insert into public.cs_settings(company_id, use_hours, day_start, day_end, work_days, auto_close_waiting_days, auto_close_resolved_days, reopen_days, csat_auto, nps_on, reg_due_days, updated_at)
  values (p_company, coalesce((p_doc->>'use_hours')::boolean, false), coalesce(nullif(p_doc->>'day_start', '')::time, '08:00'), coalesce(nullif(p_doc->>'day_end', '')::time, '17:00'), wd,
          nullif(p_doc->>'auto_close_waiting_days', '')::int, nullif(p_doc->>'auto_close_resolved_days', '')::int, coalesce(nullif(p_doc->>'reopen_days', '')::int, 7),
          coalesce((p_doc->>'csat_auto')::boolean, true), coalesce((p_doc->>'nps_on')::boolean, false), rd, now())
  on conflict (company_id) do update set use_hours = excluded.use_hours, day_start = excluded.day_start, day_end = excluded.day_end, work_days = excluded.work_days,
    auto_close_waiting_days = excluded.auto_close_waiting_days, auto_close_resolved_days = excluded.auto_close_resolved_days, reopen_days = excluded.reopen_days,
    csat_auto = excluded.csat_auto, nps_on = excluded.nps_on, reg_due_days = excluded.reg_due_days, updated_at = now();
end $$;

-- the public help page: on / off, its title; the key is made once and kept (a new key only when asked)
create or replace function public.cs_help_set(p_company uuid, p_on boolean, p_title text, p_new_key boolean) returns text
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  perform public.require_fin(p_company, 'sales');
  insert into public.cs_settings(company_id) values (p_company) on conflict (company_id) do nothing;
  update public.cs_settings set help_on = coalesce(p_on, false), help_title = nullif(left(btrim(coalesce(p_title, '')), 120), ''),
    help_key = case when help_key is null or coalesce(p_new_key, false) then replace(gen_random_uuid()::text, '-', '') else help_key end, updated_at = now()
   where company_id = p_company returning help_key into k;
  return k;
end $$;

-- category fields: [{key, label, type text|number|date|select|yesno, options[], required}]
create or replace function public.cs_fields_clean(p_fields jsonb) returns jsonb
language plpgsql immutable set search_path = public as $$
declare f jsonb; out jsonb := '[]'::jsonb; keys text[] := '{}'; k text; ty text;
begin
  if p_fields is null or jsonb_typeof(p_fields) <> 'array' then return '[]'::jsonb; end if;
  if jsonb_array_length(p_fields) > 20 then raise exception 'حد 20 حقلا لكل فئة'; end if;
  for f in select * from jsonb_array_elements(p_fields) loop
    k := lower(btrim(coalesce(f->>'key', ''))); ty := coalesce(nullif(f->>'type', ''), 'text');
    if k !~ '^[a-z][a-z0-9_]{0,29}$' then raise exception 'رمز الحقل حروف إنجليزية صغيرة وأرقام (مثل model_no)'; end if;
    if k = any(keys) then raise exception 'رمز الحقل مكرر: %', k; end if;
    if length(btrim(coalesce(f->>'label', ''))) not between 1 and 80 then raise exception 'اكتب اسم الحقل'; end if;
    if ty not in ('text','number','date','select','yesno') then raise exception 'نوع الحقل غير صحيح'; end if;
    if ty = 'select' and (jsonb_typeof(f->'options') is distinct from 'array' or jsonb_array_length(f->'options') not between 1 and 30) then raise exception 'اكتب خيارات القائمة للحقل «%»', f->>'label'; end if;
    keys := keys || k;
    out := out || jsonb_build_array(jsonb_build_object('key', k, 'label', btrim(f->>'label'), 'type', ty, 'required', coalesce((f->>'required')::boolean, false),
      'options', case when ty = 'select' then f->'options' else '[]'::jsonb end));
  end loop;
  return out;
end $$;
-- a ticket's answers checked against its category (and the parent's) fields; only defined fields are kept
create or replace function public.cs_custom_check(p_category uuid, p_custom jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f jsonb; v text; out jsonb := '{}'::jsonb;
begin
  if p_category is null then return '{}'::jsonb; end if;
  for f in select x from public.cs_categories c, jsonb_array_elements(c.fields) x
            where c.id = p_category or c.id = (select parent_id from public.cs_categories where id = p_category) loop
    v := nullif(btrim(coalesce(p_custom->>(f->>'key'), '')), '');
    if v is null then
      if coalesce((f->>'required')::boolean, false) then raise exception 'اكتب «%»', f->>'label'; end if;
      continue;
    end if;
    if f->>'type' = 'number' and v !~ '^-?\d+(\.\d+)?$' then raise exception '«%» رقم', f->>'label'; end if;
    if f->>'type' = 'date' and v !~ '^\d{4}-\d{2}-\d{2}$' then raise exception '«%» تاريخ', f->>'label'; end if;
    if f->>'type' = 'select' and not (f->'options' ? v) then raise exception 'اختر «%» من القائمة', f->>'label'; end if;
    if f->>'type' = 'yesno' and v not in ('true','false') then raise exception '«%» نعم أو لا', f->>'label'; end if;
    out := out || jsonb_build_object(f->>'key', left(v, 500));
  end loop;
  return out;
end $$;

create or replace function public.cs_category_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; par uuid := nullif(p_doc->>'parent', '')::uuid; tm uuid := nullif(p_doc->>'team', '')::uuid;
begin
  perform public.require_fin(p_company, 'sales');
  if par is not null and not exists(select 1 from public.cs_categories where id = par and company_id = p_company and parent_id is null) then raise exception 'الفئة الرئيسية غير موجودة (الفئات مستويان: رئيسية وفرعية)'; end if;
  if par is not null and par = v then raise exception 'الفئة لا تكون فرعية لنفسها'; end if;
  if v is not null and par is not null and exists(select 1 from public.cs_categories where parent_id = v) then raise exception 'لهذه الفئة فئات فرعية فلا تكون فرعية'; end if;
  if tm is not null and not exists(select 1 from public.cs_teams where id = tm and company_id = p_company) then raise exception 'الفريق غير موجود'; end if;
  if v is null then
    insert into public.cs_categories(company_id, parent_id, name, name_en, kind, priority, team_id, fields, active, sort)
    values (p_company, par, btrim(p_doc->>'name'), nullif(btrim(p_doc->>'name_en'), ''), nullif(p_doc->>'kind', ''), nullif(p_doc->>'priority', ''), tm,
            public.cs_fields_clean(p_doc->'fields'), coalesce((p_doc->>'active')::boolean, true), coalesce(nullif(p_doc->>'sort', '')::int, 100)) returning id into v;
  else
    update public.cs_categories set parent_id = par, name = btrim(p_doc->>'name'), name_en = nullif(btrim(p_doc->>'name_en'), ''), kind = nullif(p_doc->>'kind', ''),
      priority = nullif(p_doc->>'priority', ''), team_id = tm, fields = public.cs_fields_clean(p_doc->'fields'), active = coalesce((p_doc->>'active')::boolean, true),
      sort = coalesce(nullif(p_doc->>'sort', '')::int, 100) where id = v and company_id = p_company;
    if not found then raise exception 'الفئة غير موجودة'; end if;
  end if;
  return v;
end $$;

create or replace function public.cs_root_cause_save(p_company uuid, p_id uuid, p_name text, p_name_en text, p_active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id;
begin
  perform public.require_fin(p_company, 'sales');
  if v is null then
    insert into public.cs_root_causes(company_id, name, name_en, active) values (p_company, btrim(p_name), nullif(btrim(p_name_en), ''), coalesce(p_active, true)) returning id into v;
  else
    update public.cs_root_causes set name = btrim(p_name), name_en = nullif(btrim(p_name_en), ''), active = coalesce(p_active, true) where id = v and company_id = p_company;
    if not found then raise exception 'السبب غير موجود'; end if;
  end if;
  return v;
end $$;

-- a team and its members [{emp, skills[], max_open, active}]
create or replace function public.cs_team_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; m jsonb; ld uuid := nullif(p_doc->>'lead', '')::uuid; br uuid := nullif(p_doc->>'branch', '')::uuid; emps uuid[] := '{}';
  arr text[]; cats uuid[];
begin
  perform public.require_fin(p_company, 'sales');
  if ld is not null and not exists(select 1 from public.employees where id = ld and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  if br is not null and not exists(select 1 from public.branches where id = br and company_id = p_company) then raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  if br is not null and not public.branch_ok(p_company, br) then raise exception 'غير مصرح بهذا الفرع' using errcode = '42501'; end if;
  select coalesce(array_agg(x::uuid), '{}') into cats from jsonb_array_elements_text(coalesce(p_doc->'category_ids', '[]'::jsonb)) x;
  if exists(select 1 from unnest(cats) c where not exists(select 1 from public.cs_categories k where k.id = c and k.company_id = p_company)) then raise exception 'الفئة غير موجودة'; end if;
  select coalesce(array_agg(x), '{}') into arr from jsonb_array_elements_text(coalesce(p_doc->'kinds', '[]'::jsonb)) x;
  if exists(select 1 from unnest(arr) k where k not in ('support','repair','maintenance','complaint','question')) then raise exception 'نوع التذكرة غير صحيح'; end if;
  if v is null then
    insert into public.cs_teams(company_id, name, name_en, lead_emp, assign_mode, kinds, category_ids, languages, regions, item_categories, branch_id, sort, active)
    values (p_company, btrim(p_doc->>'name'), nullif(btrim(p_doc->>'name_en'), ''), ld, coalesce(nullif(p_doc->>'mode', ''), 'round_robin'), arr, cats,
      (select coalesce(array_agg(distinct lower(btrim(x))), '{}') from jsonb_array_elements_text(coalesce(p_doc->'languages', '[]'::jsonb)) x where btrim(x) ~* '^[a-z]{2}$'),
      (select coalesce(array_agg(distinct btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p_doc->'regions', '[]'::jsonb)) x where btrim(x) <> ''),
      (select coalesce(array_agg(distinct btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p_doc->'item_categories', '[]'::jsonb)) x where btrim(x) <> ''),
      br, coalesce(nullif(p_doc->>'sort', '')::int, 100), coalesce((p_doc->>'active')::boolean, true)) returning id into v;
  else
    update public.cs_teams set name = btrim(p_doc->>'name'), name_en = nullif(btrim(p_doc->>'name_en'), ''), lead_emp = ld, assign_mode = coalesce(nullif(p_doc->>'mode', ''), 'round_robin'),
      kinds = arr, category_ids = cats,
      languages = (select coalesce(array_agg(distinct lower(btrim(x))), '{}') from jsonb_array_elements_text(coalesce(p_doc->'languages', '[]'::jsonb)) x where btrim(x) ~* '^[a-z]{2}$'),
      regions = (select coalesce(array_agg(distinct btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p_doc->'regions', '[]'::jsonb)) x where btrim(x) <> ''),
      item_categories = (select coalesce(array_agg(distinct btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p_doc->'item_categories', '[]'::jsonb)) x where btrim(x) <> ''),
      branch_id = br, sort = coalesce(nullif(p_doc->>'sort', '')::int, 100), active = coalesce((p_doc->>'active')::boolean, true)
     where id = v and company_id = p_company;
    if not found then raise exception 'الفريق غير موجود'; end if;
  end if;
  if p_doc ? 'members' then
    for m in select * from jsonb_array_elements(coalesce(p_doc->'members', '[]'::jsonb)) loop
      if not exists(select 1 from public.employees where id = (m->>'emp')::uuid and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
      emps := emps || (m->>'emp')::uuid;
      insert into public.cs_team_members(team_id, company_id, employee_id, skills, max_open, active)
      values (v, p_company, (m->>'emp')::uuid, (select coalesce(array_agg(distinct btrim(x)), '{}') from jsonb_array_elements_text(coalesce(m->'skills', '[]'::jsonb)) x where btrim(x) <> ''),
              nullif(m->>'max_open', '')::int, coalesce((m->>'active')::boolean, true))
      on conflict (team_id, employee_id) do update set skills = excluded.skills, max_open = excluded.max_open, active = excluded.active;
    end loop;
    delete from public.cs_team_members where team_id = v and not (employee_id = any(emps));
  end if;
  return v;
end $$;

create or replace function public.cs_sla_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; cat uuid := nullif(p_doc->>'category', '')::uuid; par uuid := nullif(p_doc->>'party', '')::uuid;
begin
  perform public.require_fin(p_company, 'sales');
  if cat is not null and not exists(select 1 from public.cs_categories where id = cat and company_id = p_company) then raise exception 'الفئة غير موجودة'; end if;
  if par is not null and not exists(select 1 from public.parties where id = par and company_id = p_company and kind = 'customer') then raise exception 'العميل غير موجود'; end if;
  if nullif(p_doc->>'resolve_hours', '')::numeric is not null and nullif(p_doc->>'resolve_hours', '')::numeric < (p_doc->>'response_hours')::numeric then raise exception 'هدف الحل لا يكون أقل من هدف الرد'; end if;
  if v is null then
    insert into public.cs_sla_policies(company_id, name, priority, kind, category_id, party_id, response_hours, resolve_hours, active)
    values (p_company, btrim(p_doc->>'name'), nullif(p_doc->>'priority', ''), nullif(p_doc->>'kind', ''), cat, par, (p_doc->>'response_hours')::numeric,
            nullif(p_doc->>'resolve_hours', '')::numeric, coalesce((p_doc->>'active')::boolean, true)) returning id into v;
  else
    update public.cs_sla_policies set name = btrim(p_doc->>'name'), priority = nullif(p_doc->>'priority', ''), kind = nullif(p_doc->>'kind', ''), category_id = cat, party_id = par,
      response_hours = (p_doc->>'response_hours')::numeric, resolve_hours = nullif(p_doc->>'resolve_hours', '')::numeric, active = coalesce((p_doc->>'active')::boolean, true)
     where id = v and company_id = p_company;
    if not found then raise exception 'السياسة غير موجودة'; end if;
  end if;
  return v;
end $$;

-- open tickets take a changed policy at once (their targets are counted again from when they were opened)
create or replace function public.cs_sla_reapply(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.require_fin(p_company, 'sales');
  perform set_config('waad.cs_recalc', '1', true);
  update public.service_tickets set updated_at = updated_at where company_id = p_company and status in ('new','open','waiting');
  get diagnostics n = row_count;
  perform set_config('waad.cs_recalc', '', true);
  return n;
end $$;

create or replace function public.cs_esc_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; tm uuid := nullif(p_doc->>'team', '')::uuid; tt uuid := nullif(p_doc->>'to_team', '')::uuid; ne uuid := nullif(p_doc->>'notify_emp', '')::uuid;
  nt text := coalesce(nullif(p_doc->>'notify', ''), 'lead');
begin
  perform public.require_fin(p_company, 'sales');
  if tm is not null and not exists(select 1 from public.cs_teams where id = tm and company_id = p_company) then raise exception 'الفريق غير موجود'; end if;
  if tt is not null and not exists(select 1 from public.cs_teams where id = tt and company_id = p_company) then raise exception 'الفريق غير موجود'; end if;
  if ne is not null and not exists(select 1 from public.employees where id = ne and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  if nt = 'person' and ne is null then raise exception 'اختر الموظف الذي يُنبَّه'; end if;
  if nt = 'none' and not coalesce((p_doc->>'raise')::boolean, false) and tt is null then raise exception 'اختر إجراء للتصعيد: تنبيه أو رفع الأولوية أو نقل لفريق'; end if;
  if v is null then
    insert into public.cs_esc_rules(company_id, name, metric, offset_min, priority, team_id, notify, notify_emp, raise_priority, to_team, active, sort)
    values (p_company, btrim(p_doc->>'name'), coalesce(nullif(p_doc->>'metric', ''), 'resolve'), coalesce(nullif(p_doc->>'offset_min', '')::int, 0), nullif(p_doc->>'priority', ''),
            tm, nt, ne, coalesce((p_doc->>'raise')::boolean, false), tt, coalesce((p_doc->>'active')::boolean, true), coalesce(nullif(p_doc->>'sort', '')::int, 100)) returning id into v;
  else
    update public.cs_esc_rules set name = btrim(p_doc->>'name'), metric = coalesce(nullif(p_doc->>'metric', ''), 'resolve'), offset_min = coalesce(nullif(p_doc->>'offset_min', '')::int, 0),
      priority = nullif(p_doc->>'priority', ''), team_id = tm, notify = nt, notify_emp = ne, raise_priority = coalesce((p_doc->>'raise')::boolean, false), to_team = tt,
      active = coalesce((p_doc->>'active')::boolean, true), sort = coalesce(nullif(p_doc->>'sort', '')::int, 100) where id = v and company_id = p_company;
    if not found then raise exception 'القاعدة غير موجودة'; end if;
  end if;
  return v;
end $$;

create or replace function public.cs_macro_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; tm uuid := nullif(p_doc->>'team', '')::uuid;
begin
  perform public.require_fin(p_company, 'sales');
  if tm is not null and not exists(select 1 from public.cs_teams where id = tm and company_id = p_company) then raise exception 'الفريق غير موجود'; end if;
  if v is null then
    insert into public.cs_macros(company_id, name, body, internal, set_status, set_priority, team_id, active)
    values (p_company, btrim(p_doc->>'name'), btrim(p_doc->>'body'), coalesce((p_doc->>'internal')::boolean, false), nullif(p_doc->>'status', ''), nullif(p_doc->>'priority', ''), tm,
            coalesce((p_doc->>'active')::boolean, true)) returning id into v;
  else
    update public.cs_macros set name = btrim(p_doc->>'name'), body = btrim(p_doc->>'body'), internal = coalesce((p_doc->>'internal')::boolean, false),
      set_status = nullif(p_doc->>'status', ''), set_priority = nullif(p_doc->>'priority', ''), team_id = tm, active = coalesce((p_doc->>'active')::boolean, true)
     where id = v and company_id = p_company;
    if not found then raise exception 'الرد الجاهز غير موجود'; end if;
  end if;
  return v;
end $$;

/* ================= 12. working a ticket ================= */
-- ticket_save (0157) now also takes: category, custom, team, root_cause, language, region, branch, contract; an agent of the ticket may change it
create or replace function public.ticket_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; w jsonb; t public.service_tickets; cat uuid; cu jsonb; rc uuid; tm uuid; br uuid; ct uuid; st text;
begin
  if v is null then
    if not public.cs_agent(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  else
    select * into t from public.service_tickets where id = v and company_id = p_company;
    if not found or not public.cs_can_ticket(v) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if t.merged_into is not null then raise exception 'التذكرة مدموجة في تذكرة أخرى'; end if;
  end if;
  if nullif(p_doc->>'party', '') is not null and not exists(select 1 from public.parties where id = (p_doc->>'party')::uuid and company_id = p_company and kind = 'customer') then raise exception 'العميل غير موجود'; end if;
  if nullif(p_doc->>'assigned', '') is not null and not exists(select 1 from public.employees where id = (p_doc->>'assigned')::uuid and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  if nullif(p_doc->>'item', '') is not null and not exists(select 1 from public.items where id = (p_doc->>'item')::uuid and company_id = p_company) then raise exception 'الصنف غير موجود'; end if;
  cat := case when p_doc ? 'category' then nullif(p_doc->>'category', '')::uuid else t.category_id end;
  if cat is not null and not exists(select 1 from public.cs_categories where id = cat and company_id = p_company) then raise exception 'الفئة غير موجودة'; end if;
  rc := case when p_doc ? 'root_cause' then nullif(p_doc->>'root_cause', '')::uuid else t.root_cause_id end;
  if rc is not null and not exists(select 1 from public.cs_root_causes where id = rc and company_id = p_company) then raise exception 'السبب غير موجود'; end if;
  tm := case when p_doc ? 'team' then nullif(p_doc->>'team', '')::uuid else t.team_id end;
  if tm is not null and not exists(select 1 from public.cs_teams where id = tm and company_id = p_company) then raise exception 'الفريق غير موجود'; end if;
  br := case when p_doc ? 'branch' then nullif(p_doc->>'branch', '')::uuid else t.branch_id end;
  if br is not null and (not exists(select 1 from public.branches where id = br and company_id = p_company) or not public.branch_ok(p_company, br)) then raise exception 'غير مصرح بهذا الفرع' using errcode = '42501'; end if;
  ct := case when p_doc ? 'contract' then nullif(p_doc->>'contract', '')::uuid else t.contract_id end;
  if ct is not null and not exists(select 1 from public.cs_contracts where id = ct and company_id = p_company) then raise exception 'العقد غير موجود'; end if;
  cu := public.cs_custom_check(cat, case when p_doc ? 'custom' then p_doc->'custom' else coalesce(t.custom, '{}'::jsonb) end);
  if nullif(p_doc->>'invoice', '') is not null and nullif(p_doc->>'item', '') is not null and public.fin_can(p_company, 'sales') then
    w := public.warranty_lookup(p_company, (p_doc->>'invoice')::uuid, (p_doc->>'item')::uuid); end if;
  if v is null then
    insert into public.service_tickets(company_id, no, party_id, contact, kind, subject, description, item_id, serial, invoice_id, warranty_until, priority, assigned_to,
      category_id, custom, team_id, language, region, branch_id, contract_id)
    values (p_company, public.next_doc_no(p_company, 'TK'), nullif(p_doc->>'party', '')::uuid, nullif(btrim(p_doc->>'contact'), ''), coalesce(nullif(p_doc->>'kind', ''), 'support'),
            btrim(p_doc->>'subject'), nullif(btrim(p_doc->>'description'), ''), nullif(p_doc->>'item', '')::uuid, nullif(btrim(p_doc->>'serial'), ''),
            nullif(p_doc->>'invoice', '')::uuid, (w->>'until')::date, coalesce(nullif(p_doc->>'priority', ''), 'normal'), nullif(p_doc->>'assigned', '')::uuid,
            cat, cu, tm, coalesce(nullif(p_doc->>'language', ''), 'ar'), nullif(btrim(p_doc->>'region'), ''), br, ct) returning id into v;
  else
    st := coalesce(nullif(p_doc->>'status', ''), t.status);
    if st in ('resolved','closed') and t.status not in ('resolved','closed') then
      if nullif(btrim(coalesce(case when p_doc ? 'resolution' then p_doc->>'resolution' end, t.resolution, '')), '') is null then raise exception 'اكتب الحل قبل إغلاق التذكرة'; end if;
      if coalesce(nullif(p_doc->>'kind', ''), t.kind) = 'complaint' and rc is null and exists(select 1 from public.cs_root_causes where company_id = p_company and active) then
        raise exception 'اختر السبب الجذري للشكوى قبل إغلاقها'; end if;
    end if;
    update public.service_tickets set kind = coalesce(nullif(p_doc->>'kind', ''), kind), priority = coalesce(nullif(p_doc->>'priority', ''), priority),
      status = st, assigned_to = case when p_doc ? 'assigned' then nullif(p_doc->>'assigned', '')::uuid else assigned_to end,
      resolution = case when p_doc ? 'resolution' then nullif(btrim(p_doc->>'resolution'), '') else resolution end,
      category_id = cat, custom = cu, root_cause_id = rc, team_id = tm, branch_id = br, contract_id = ct,
      language = coalesce(nullif(p_doc->>'language', ''), language), region = case when p_doc ? 'region' then nullif(btrim(p_doc->>'region'), '') else region end,
      updated_at = now() where id = v;
  end if;
  return v;
end $$;

create or replace function public.ticket_note(p_id uuid, p_body text, p_internal boolean) returns void
language plpgsql security definer set search_path = public as $$
declare t public.service_tickets;
begin
  select * into t from public.service_tickets where id = p_id;
  if not found or not public.cs_can_ticket(p_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.ticket_notes(ticket_id, company_id, side, body) values (p_id, t.company_id, case when coalesce(p_internal, false) then 'internal' else 'staff' end, btrim(p_body));
  update public.service_tickets set updated_at = now(), status = case when status = 'new' then 'open' else status end where id = p_id;
end $$;

-- a canned reply: the text (as the agent edited it, else the template filled in) goes on the ticket, then its status / priority
create or replace function public.cs_macro_apply(p_ticket uuid, p_macro uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.service_tickets; m public.cs_macros; b text; st text;
begin
  select * into t from public.service_tickets where id = p_ticket;
  if not found or not public.cs_can_ticket(p_ticket) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into m from public.cs_macros where id = p_macro and company_id = t.company_id and active;
  if not found then raise exception 'الرد الجاهز غير موجود'; end if;
  b := coalesce(nullif(btrim(p_body), ''), public.cs_render(m.body, jsonb_build_object('customer', coalesce((select p.name from public.parties p where p.id = t.party_id), t.contact, ''),
         'ticket', t.no, 'subject', t.subject, 'company', (select c.name from public.companies c where c.id = t.company_id),
         'agent', coalesce((select e.full_name from public.employees e where e.id = public.my_employee(t.company_id)), ''))));
  perform public.ticket_note(p_ticket, left(b, 5000), m.internal);
  st := coalesce(m.set_status, null);
  update public.service_tickets set status = coalesce(st, status), priority = coalesce(m.set_priority, priority),
    resolution = case when st in ('resolved','closed') then coalesce(resolution, left(b, 3000)) else resolution end, updated_at = now() where id = p_ticket;
  update public.cs_macros set uses = uses + 1 where id = m.id;
  insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (p_ticket, t.company_id, 'macro', m.name);
end $$;

-- time spent on a ticket; under a service contract it is taken from its hours
create or replace function public.cs_ticket_time(p_ticket uuid, p_hours numeric, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.service_tickets;
begin
  select * into t from public.service_tickets where id = p_ticket;
  if not found or not public.cs_can_ticket(p_ticket) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_hours is null or p_hours <= 0 or p_hours > 24 then raise exception 'الساعات من 0.25 إلى 24 في المرة'; end if;
  update public.service_tickets set time_spent_h = time_spent_h + round(p_hours, 2), updated_at = now() where id = p_ticket;
  if t.contract_id is not null then
    insert into public.cs_contract_usage(contract_id, company_id, ticket_id, kind, qty, note) values (t.contract_id, t.company_id, p_ticket, 'hours', round(p_hours, 2), left(nullif(btrim(p_note), ''), 300));
  end if;
  insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (p_ticket, t.company_id, 'time', round(p_hours, 2) || coalesce(' — ' || left(nullif(btrim(p_note), ''), 200), ''));
end $$;

-- a duplicate goes into the main ticket: its messages, articles and RMAs move, and it is closed pointing at the main one
create or replace function public.cs_ticket_merge(p_src uuid, p_dst uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s public.service_tickets; d public.service_tickets;
begin
  select * into s from public.service_tickets where id = p_src;
  select * into d from public.service_tickets where id = p_dst;
  if s.id is null or d.id is null or s.company_id <> d.company_id or not public.cs_can_ticket(p_src) or not public.cs_can_ticket(p_dst) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s.id = d.id then raise exception 'اختر تذكرة أخرى'; end if;
  if s.merged_into is not null or d.merged_into is not null then raise exception 'التذكرة مدموجة من قبل'; end if;
  if d.status = 'closed' then raise exception 'لا تُدمج في تذكرة مغلقة'; end if;
  if s.party_id is not null and d.party_id is not null and s.party_id <> d.party_id then raise exception 'تذاكر عملاء مختلفين لا تُدمج'; end if;
  update public.ticket_notes set ticket_id = d.id where ticket_id = s.id;
  insert into public.ticket_notes(ticket_id, company_id, side, body) values (d.id, d.company_id, 'internal', 'دُمجت فيها التذكرة ' || s.no || ': ' || s.subject || coalesce(E'\n' || s.description, ''));
  insert into public.cs_ticket_articles(ticket_id, article_id, company_id) select d.id, a.article_id, a.company_id from public.cs_ticket_articles a where a.ticket_id = s.id on conflict do nothing;
  update public.cs_rma set ticket_id = d.id where ticket_id = s.id;
  update public.service_tickets set parent_id = null where parent_id = s.id and id <> d.id;
  update public.service_tickets set party_id = coalesce(party_id, s.party_id), updated_at = now() where id = d.id;
  update public.service_tickets set merged_into = d.id, status = 'closed', resolution = left('دُمجت في التذكرة ' || d.no, 3000), updated_at = now() where id = s.id;
  insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (s.id, s.company_id, 'merged', '→ ' || d.no), (d.id, d.company_id, 'merged', '← ' || s.no);
end $$;

-- parent / child: one level (a parent has no parent); resolving the parent resolves its open children (cs_ticket_aiu)
create or replace function public.cs_ticket_link(p_child uuid, p_parent uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.service_tickets; p public.service_tickets;
begin
  select * into c from public.service_tickets where id = p_child;
  if not found or not public.cs_can_ticket(p_child) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_parent is not null then
    select * into p from public.service_tickets where id = p_parent and company_id = c.company_id;
    if not found or not public.cs_can_ticket(p_parent) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if p.id = c.id then raise exception 'اختر تذكرة أخرى'; end if;
    if p.parent_id is not null then raise exception 'التذكرة الأم مرتبطة بتذكرة أخرى (مستوى واحد فقط)'; end if;
    if exists(select 1 from public.service_tickets where parent_id = c.id) then raise exception 'لهذه التذكرة تذاكر فرعية فلا تكون فرعية'; end if;
  end if;
  update public.service_tickets set parent_id = p_parent, updated_at = now() where id = p_child;
  insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (p_child, c.company_id, 'linked', coalesce('→ ' || p.no, '—'));
end $$;

create or replace function public.cs_problem_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; rc uuid := nullif(p_doc->>'root_cause', '')::uuid; ow uuid := nullif(p_doc->>'owner', '')::uuid; st text := coalesce(nullif(p_doc->>'status', ''), 'open');
begin
  if not public.cs_agent(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if rc is not null and not exists(select 1 from public.cs_root_causes where id = rc and company_id = p_company) then raise exception 'السبب غير موجود'; end if;
  if ow is not null and not exists(select 1 from public.employees where id = ow and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  if st not in ('open','known_error') then raise exception 'تُحل المشكلة من زر «حل المشكلة»'; end if;
  if v is null then
    insert into public.cs_problems(company_id, no, title, description, status, workaround, root_cause_id, owner_emp)
    values (p_company, public.next_doc_no(p_company, 'CPR'), btrim(p_doc->>'title'), nullif(btrim(p_doc->>'description'), ''), st, nullif(btrim(p_doc->>'workaround'), ''), rc, ow) returning id into v;
  else
    update public.cs_problems set title = btrim(p_doc->>'title'), description = nullif(btrim(p_doc->>'description'), ''), status = st, workaround = nullif(btrim(p_doc->>'workaround'), ''),
      root_cause_id = rc, owner_emp = ow where id = v and company_id = p_company and status <> 'resolved';
    if not found then raise exception 'المشكلة غير موجودة أو حُلّت'; end if;
  end if;
  return v;
end $$;
create or replace function public.cs_ticket_problem(p_ticket uuid, p_problem uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t public.service_tickets; pr public.cs_problems;
begin
  select * into t from public.service_tickets where id = p_ticket;
  if not found or not public.cs_can_ticket(p_ticket) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_problem is not null then
    select * into pr from public.cs_problems where id = p_problem and company_id = t.company_id;
    if not found then raise exception 'المشكلة غير موجودة'; end if;
  end if;
  update public.service_tickets set problem_id = p_problem, updated_at = now() where id = p_ticket;
  insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (p_ticket, t.company_id, 'problem', coalesce(pr.no, '—'));
end $$;
-- the fix of a problem: its open tickets may be resolved with it at once (each customer then gets his CSAT link)
create or replace function public.cs_problem_resolve(p_id uuid, p_resolution text, p_close_tickets boolean) returns int
language plpgsql security definer set search_path = public as $$
declare pr public.cs_problems; n int := 0;
begin
  select * into pr from public.cs_problems where id = p_id;
  if not found or not public.cs_agent(pr.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.status = 'resolved' then raise exception 'حُلّت هذه المشكلة من قبل'; end if;
  if length(btrim(coalesce(p_resolution, ''))) < 3 then raise exception 'اكتب الحل'; end if;
  update public.cs_problems set status = 'resolved', resolution = left(btrim(p_resolution), 3000), resolved_at = now() where id = p_id;
  if coalesce(p_close_tickets, false) then
    update public.service_tickets set status = 'resolved', resolution = coalesce(resolution, left(btrim(p_resolution), 3000)), root_cause_id = coalesce(root_cause_id, pr.root_cause_id), updated_at = now()
     where problem_id = p_id and status in ('new','open','waiting');
    get diagnostics n = row_count;
  end if;
  return n;
end $$;

/* ================= 13. escalation, auto-close (on the tickets screen for its company; every 10 minutes for all by the notify job) ================= */
create or replace function public.cs_run_co(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.cs_esc_rules; t public.service_tickets; st public.cs_settings; lv text[] := array['low','normal','high','urgent']; tgt uuid; ne int := 0; nc int := 0; k int;
begin
  for r in select * from public.cs_esc_rules where company_id = p_company and active order by sort, created_at loop
    for t in select x.* from public.service_tickets x where x.company_id = p_company and x.status in ('new','open','waiting') and x.merged_into is null
        and (r.priority is null or x.priority = r.priority) and (r.team_id is null or x.team_id = r.team_id)
        and case when r.metric = 'response' then x.first_reply_at is null and x.response_due is not null and now() >= x.response_due + make_interval(mins => r.offset_min)
                 else x.paused_at is null and x.resolve_due is not null and now() >= x.resolve_due + make_interval(mins => r.offset_min) end
        and not exists(select 1 from public.cs_ticket_events ev where ev.ticket_id = x.id and ev.rule_id = r.id)
        order by x.created_at limit 500 loop
      update public.service_tickets set
          priority = case when r.raise_priority and t.priority <> 'urgent' then lv[array_position(lv, t.priority) + 1] else priority end,
          team_id = coalesce(r.to_team, team_id),
          assigned_to = case when r.to_team is not null and r.to_team is distinct from t.team_id then null else assigned_to end,
          escalation_level = escalation_level + 1, escalated_at = now(), updated_at = now()
       where id = t.id;
      tgt := case r.notify when 'lead' then (select lead_emp from public.cs_teams where id = coalesce(r.to_team, t.team_id))
                           when 'assignee' then (select assigned_to from public.service_tickets where id = t.id)
                           when 'person' then r.notify_emp end;
      insert into public.cs_ticket_events(ticket_id, company_id, kind, rule_id, target_emp, detail, by_user) values (t.id, p_company, 'escalated', r.id, tgt, r.name, null);
      ne := ne + 1;
    end loop;
  end loop;
  select * into st from public.cs_settings where company_id = p_company;
  if st.company_id is null or st.auto_close_waiting_days is not null then
    with c as (update public.service_tickets set status = 'closed', auto_closed = true, resolution = coalesce(resolution, 'أُغلقت تلقائيا لعدم رد العميل'), updated_at = now()
                where company_id = p_company and status = 'waiting' and paused_at < now() - make_interval(days => coalesce(st.auto_close_waiting_days, 7)) returning id)
    insert into public.cs_ticket_events(ticket_id, company_id, kind, detail, by_user) select id, p_company, 'auto_closed', 'waiting', null from c;
    get diagnostics k = row_count; nc := nc + k;
  end if;
  if st.company_id is null or st.auto_close_resolved_days is not null then
    with c as (update public.service_tickets set status = 'closed', auto_closed = true, updated_at = now()
                where company_id = p_company and status = 'resolved' and resolved_at < now() - make_interval(days => coalesce(st.auto_close_resolved_days, 3)) returning id)
    insert into public.cs_ticket_events(ticket_id, company_id, kind, detail, by_user) select id, p_company, 'auto_closed', 'resolved', null from c;
    get diagnostics k = row_count; nc := nc + k;
  end if;
  return jsonb_build_object('escalated', ne, 'closed', nc);
end $$;
create or replace function public.cs_run(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.cs_agent(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.cs_run_co(p_company);
end $$;
-- the notify job (.github/workflows/notify.yml): every company with live tickets; counts only
create or replace function public.cs_sweep() returns jsonb
language plpgsql security definer set search_path = public as $$
declare c uuid; r jsonb; ne int := 0; nc int := 0; n int := 0;
begin
  for c in select distinct company_id from public.service_tickets where status in ('new','open','waiting','resolved') loop
    r := public.cs_run_co(c); ne := ne + (r->>'escalated')::int; nc := nc + (r->>'closed')::int; n := n + 1;
  end loop;
  return jsonb_build_object('companies', n, 'escalated', ne, 'closed', nc);
end $$;

-- the bell: tickets escalated to me, mine close to (or past) their target; for managers: breaches, poor ratings, authority complaints due
create or replace function public.cs_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); mgr boolean := public.fin_can(p_company, 'sales');
begin
  if not public.cs_agent(p_company) then return null; end if;
  return jsonb_build_object(
    'escalated', (select count(distinct ev.ticket_id) from public.cs_ticket_events ev join public.service_tickets t on t.id = ev.ticket_id
       where ev.company_id = p_company and ev.kind = 'escalated' and me is not null and ev.target_emp = me and ev.at > now() - interval '7 days' and t.status in ('new','open','waiting')),
    'mine_due', (select count(*) from public.service_tickets t where t.company_id = p_company and me is not null and t.assigned_to = me and t.status in ('new','open','waiting')
       and ((t.first_reply_at is null and t.response_due < now() + interval '1 hour') or (t.paused_at is null and t.resolve_due < now() + interval '2 hours'))),
    'breached', case when mgr then (select count(*) from public.service_tickets t where t.company_id = p_company and t.status in ('new','open','waiting')
       and ((t.first_reply_at is null and t.response_due < now()) or (t.paused_at is null and t.resolve_due < now()))) end,
    'poor_csat', case when mgr then (select count(*) from public.csat_requests r where r.company_id = p_company and r.answered_at > now() - interval '30 days'
       and r.followup_at is null and (r.score <= 2 or r.nps <= 6)) end,
    'reg_due', case when mgr then (select count(*) from public.cs_reg_complaints g where g.company_id = p_company and g.status = 'open' and g.due_on <= public.riyadh_today() + 3) end);
end $$;

/* ================= 14. knowledge base ================= */
create or replace function public.cs_kb_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; cat uuid := nullif(p_doc->>'category', '')::uuid; tg text[];
begin
  perform public.require_fin(p_company, 'sales');
  if cat is not null and not exists(select 1 from public.cs_categories where id = cat and company_id = p_company) then raise exception 'الفئة غير موجودة'; end if;
  select coalesce(array_agg(distinct left(btrim(x), 40)), '{}') into tg from jsonb_array_elements_text(coalesce(p_doc->'tags', '[]'::jsonb)) x where btrim(x) <> '';
  if cardinality(tg) > 20 then raise exception 'حد 20 كلمة مفتاحية'; end if;
  if v is null then
    insert into public.cs_kb_articles(company_id, title, title_en, body, body_en, audience, category_id, tags, status)
    values (p_company, btrim(p_doc->>'title'), nullif(btrim(p_doc->>'title_en'), ''), btrim(p_doc->>'body'), nullif(btrim(p_doc->>'body_en'), ''),
            coalesce(nullif(p_doc->>'audience', ''), 'internal'), cat, tg, coalesce(nullif(p_doc->>'status', ''), 'draft')) returning id into v;
  else
    update public.cs_kb_articles set title = btrim(p_doc->>'title'), title_en = nullif(btrim(p_doc->>'title_en'), ''), body = btrim(p_doc->>'body'), body_en = nullif(btrim(p_doc->>'body_en'), ''),
      audience = coalesce(nullif(p_doc->>'audience', ''), 'internal'), category_id = cat, tags = tg, status = coalesce(nullif(p_doc->>'status', ''), 'draft'),
      updated_by = (select auth.uid()), updated_at = now() where id = v and company_id = p_company;
    if not found then raise exception 'المقال غير موجود'; end if;
  end if;
  return v;
end $$;

-- search: every word (two letters or more) scored in the title ×3, the keywords ×2, the text ×1 (Arabic letters folded)
create or replace function public.cs_kb_find(p_company uuid, p_q text, p_public boolean, p_limit int) returns jsonb
language sql stable security definer set search_path = public as $$
  with w as (select distinct x from regexp_split_to_table(public.cs_norm(left(coalesce(p_q, ''), 300)), '[[:space:][:punct:]،؛؟]+') x where length(x) >= 2 limit 12),
  sc as (select a.id, a.title, a.title_en, a.audience, a.status, a.category_id, left(a.body, 220) as snippet, left(coalesce(a.body_en, ''), 220) as snippet_en, a.updated_at,
               (select coalesce(sum((strpos(public.cs_norm(a.title || ' ' || coalesce(a.title_en, '')), w.x) > 0)::int * 3
                      + (exists(select 1 from unnest(a.tags) g where public.cs_norm(g) = w.x))::int * 2
                      + (strpos(public.cs_norm(a.body || ' ' || coalesce(a.body_en, '')), w.x) > 0)::int), 0) from w) as score
          from public.cs_kb_articles a
         where a.company_id = p_company and (not p_public or (a.audience = 'public' and a.status = 'published')) and a.status <> 'archived')
  select coalesce(jsonb_agg(to_jsonb(k) order by k.score desc, k.updated_at desc), '[]'::jsonb)
    from (select * from sc where sc.score > 0 or not exists(select 1 from w) order by sc.score desc, sc.updated_at desc limit greatest(1, least(coalesce(p_limit, 20), 50))) k
$$;
create or replace function public.cs_kb_search(p_company uuid, p_q text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.cs_agent(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.cs_kb_find(p_company, p_q, false, 20);
end $$;
create or replace function public.cs_kb_link(p_ticket uuid, p_article uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare t public.service_tickets; a public.cs_kb_articles;
begin
  select * into t from public.service_tickets where id = p_ticket;
  if not found or not public.cs_can_ticket(p_ticket) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into a from public.cs_kb_articles where id = p_article and company_id = t.company_id;
  if not found then raise exception 'المقال غير موجود'; end if;
  if coalesce(p_on, true) then
    insert into public.cs_ticket_articles(ticket_id, article_id, company_id) values (p_ticket, p_article, t.company_id) on conflict do nothing;
    insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (p_ticket, t.company_id, 'article', left(a.title, 200));
  else
    delete from public.cs_ticket_articles where ticket_id = p_ticket and article_id = p_article;
  end if;
end $$;

-- anon: the company's public help page #/hc/<key> (published public articles only)
create or replace function public.cs_help_view(p_key text, p_q text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st public.cs_settings; c public.companies;
begin
  if p_key is null or p_key !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into st from public.cs_settings where help_key = p_key and help_on;
  if not found then return null; end if;
  select * into c from public.companies where id = st.company_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'title', st.help_title,
    'categories', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'name_en', k.name_en) order by k.sort, k.name) from public.cs_categories k
       where k.company_id = st.company_id and k.active and exists(select 1 from public.cs_kb_articles a where a.category_id = k.id and a.audience = 'public' and a.status = 'published')), '[]'::jsonb),
    'articles', (select coalesce(jsonb_agg(x - 'audience' - 'status' - 'score'), '[]'::jsonb) from jsonb_array_elements(public.cs_kb_find(st.company_id, p_q, true, 50)) x));
end $$;
create or replace function public.cs_help_article(p_key text, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare st public.cs_settings; a public.cs_kb_articles;
begin
  if p_key is null or p_key !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into st from public.cs_settings where help_key = p_key and help_on;
  if not found then return null; end if;
  select * into a from public.cs_kb_articles where id = p_id and company_id = st.company_id and audience = 'public' and status = 'published';
  if not found then return null; end if;
  update public.cs_kb_articles set views = views + 1 where id = a.id;
  return jsonb_build_object('id', a.id, 'title', a.title, 'title_en', a.title_en, 'body', a.body, 'body_en', a.body_en, 'updated_at', a.updated_at, 'tags', to_jsonb(a.tags));
end $$;
create or replace function public.cs_help_vote(p_key text, p_id uuid, p_yes boolean) returns void
language plpgsql security definer set search_path = public as $$
declare st public.cs_settings;
begin
  if p_key is null or p_key !~ '^[0-9a-f]{32}$' or p_yes is null then raise exception 'رابط غير صحيح'; end if;
  select * into st from public.cs_settings where help_key = p_key and help_on;
  if not found then raise exception 'رابط غير صحيح'; end if;
  update public.cs_kb_articles set helpful_yes = helpful_yes + (p_yes)::int, helpful_no = helpful_no + (not p_yes)::int
   where id = p_id and company_id = st.company_id and audience = 'public' and status = 'published';
end $$;

/* ================= 15. the customer portal: suggested articles, replies, the rating link ================= */
create or replace function public.cs_portal_suggest(p_token text, p_text text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l public.portal_links;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into l from public.portal_links where token = p_token and revoked_at is null;
  if not found then return null; end if;
  if length(btrim(coalesce(p_text, ''))) < 3 then return '[]'::jsonb; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', x->>'id', 'title', x->>'title', 'title_en', x->>'title_en', 'snippet', x->>'snippet', 'snippet_en', x->>'snippet_en')), '[]'::jsonb)
            from jsonb_array_elements(public.cs_kb_find(l.company_id, p_text, true, 5)) x);
end $$;
create or replace function public.cs_portal_article(p_token text, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l public.portal_links; a public.cs_kb_articles;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into l from public.portal_links where token = p_token and revoked_at is null;
  if not found then return null; end if;
  select * into a from public.cs_kb_articles where id = p_id and company_id = l.company_id and audience = 'public' and status = 'published';
  if not found then return null; end if;
  update public.cs_kb_articles set views = views + 1 where id = a.id;
  return jsonb_build_object('id', a.id, 'title', a.title, 'title_en', a.title_en, 'body', a.body, 'body_en', a.body_en);
end $$;
-- the customer answers on his ticket: a waiting ticket starts again; a resolved (or closed within the reopen days) one reopens
create or replace function public.cs_portal_reply(p_token text, p_no text, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.portal_links; t public.service_tickets; st public.cs_settings;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'رابط غير صحيح'; end if;
  select * into l from public.portal_links where token = p_token and revoked_at is null;
  if not found then raise exception 'رابط غير صحيح'; end if;
  if length(btrim(coalesce(p_body, ''))) < 2 then raise exception 'اكتب ردك'; end if;
  select * into t from public.service_tickets where company_id = l.company_id and party_id = l.party_id and no = p_no and merged_into is null;
  if not found then raise exception 'التذكرة غير موجودة'; end if;
  if (select count(*) from public.ticket_notes n where n.ticket_id = t.id and n.side = 'customer' and n.created_at > now() - interval '1 day') >= 30 then raise exception 'حد 30 ردا في اليوم'; end if;
  select * into st from public.cs_settings where company_id = l.company_id;
  if t.status in ('resolved','closed') and coalesce(t.resolved_at, t.updated_at) < now() - make_interval(days => coalesce(st.reopen_days, 7)) then
    raise exception 'أُغلقت هذه التذكرة، افتح طلبا جديدا'; end if;
  insert into public.ticket_notes(ticket_id, company_id, side, body, by_user) values (t.id, t.company_id, 'customer', left(btrim(p_body), 5000), null);
  update public.service_tickets set status = case when status in ('resolved','closed','waiting') then 'open' else status end, updated_at = now() where id = t.id;
end $$;
-- portal_tickets (0157) + the rating link of a resolved ticket and whether the customer may still answer
create or replace function public.portal_tickets(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l public.portal_links; rd int;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into l from public.portal_links where token = p_token and revoked_at is null;
  if not found then return null; end if;
  rd := coalesce((select reopen_days from public.cs_settings where company_id = l.company_id), 7);
  return coalesce((select jsonb_agg(jsonb_build_object('no', t.no, 'subject', t.subject, 'status', t.status, 'at', t.created_at, 'resolution', t.resolution,
      'reply', t.status not in ('resolved','closed') or coalesce(t.resolved_at, t.updated_at) >= now() - make_interval(days => rd),
      'csat', (select r.token from public.csat_requests r where r.ref_kind = 'ticket' and r.ref_id = t.id and r.answered_at is null and r.created_at > now() - interval '60 days' limit 1),
      'notes', coalesce((select jsonb_agg(jsonb_build_object('side', n.side, 'body', n.body, 'at', n.created_at) order by n.created_at) from public.ticket_notes n where n.ticket_id = t.id and n.side <> 'internal'), '[]'))
      order by t.created_at desc) from public.service_tickets t where t.company_id = l.company_id and t.party_id = l.party_id and t.merged_into is null), '[]');
end $$;

/* ================= 16. CSAT: NPS on the same link, follow-up ================= */
create or replace function public.csat_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.csat_requests; c public.companies;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into r from public.csat_requests where token = p_token; if not found then return null; end if;
  select * into c from public.companies where id = r.company_id;
  return jsonb_build_object('company', c.name, 'logo', c.logo, 'ref', r.ref_label, 'kind', r.ref_kind, 'answered', r.answered_at is not null, 'expired', r.created_at < now() - interval '60 days',
    'nps', coalesce((select s.nps_on from public.cs_settings s where s.company_id = r.company_id), false), 'nps_done', r.nps is not null);
end $$;
create or replace function public.csat_nps(p_token text, p_nps int) returns void
language plpgsql security definer set search_path = public as $$
declare r public.csat_requests;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'رابط غير صحيح'; end if;
  select * into r from public.csat_requests where token = p_token for update;
  if not found then raise exception 'رابط غير صحيح'; end if;
  if r.created_at < now() - interval '60 days' then raise exception 'انتهت صلاحية الرابط'; end if;
  if r.nps is not null then raise exception 'شكرا، وصلنا تقييمك من قبل'; end if;
  if p_nps is null or p_nps not between 0 and 10 then raise exception 'اختر رقما من 0 إلى 10'; end if;
  update public.csat_requests set nps = p_nps, nps_at = now() where id = r.id;
end $$;
create or replace function public.cs_csat_followup(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.csat_requests;
begin
  select * into r from public.csat_requests where id = p_id;
  if not found or not public.fin_can(r.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ما تم مع العميل'; end if;
  update public.csat_requests set followup_note = left(btrim(p_note), 1000), followup_at = now(), followup_by = (select auth.uid()) where id = p_id;
end $$;

/* ================= 17. service contracts ================= */
create or replace function public.cs_contract_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; par uuid := nullif(p_doc->>'party', '')::uuid; sl uuid := nullif(p_doc->>'sla', '')::uuid; ag uuid := nullif(p_doc->>'agreement', '')::uuid;
begin
  perform public.require_fin(p_company, 'sales');
  if par is null or not exists(select 1 from public.parties where id = par and company_id = p_company and kind = 'customer') then raise exception 'العميل غير موجود'; end if;
  if sl is not null and not exists(select 1 from public.cs_sla_policies where id = sl and company_id = p_company) then raise exception 'السياسة غير موجودة'; end if;
  if ag is not null and not exists(select 1 from public.agreements where id = ag and company_id = p_company) then raise exception 'العقد غير موجود'; end if;
  if v is null then
    insert into public.cs_contracts(company_id, no, party_id, name, starts, ends, sla_policy_id, tickets_total, hours_total, visits_total, agreement_id, status, notes)
    values (p_company, public.next_doc_no(p_company, 'SC'), par, btrim(p_doc->>'name'), (p_doc->>'starts')::date, nullif(p_doc->>'ends', '')::date, sl,
            nullif(p_doc->>'tickets', '')::int, nullif(p_doc->>'hours', '')::numeric, nullif(p_doc->>'visits', '')::int, ag, coalesce(nullif(p_doc->>'status', ''), 'active'),
            nullif(btrim(p_doc->>'notes'), '')) returning id into v;
  else
    update public.cs_contracts set party_id = par, name = btrim(p_doc->>'name'), starts = (p_doc->>'starts')::date, ends = nullif(p_doc->>'ends', '')::date, sla_policy_id = sl,
      tickets_total = nullif(p_doc->>'tickets', '')::int, hours_total = nullif(p_doc->>'hours', '')::numeric, visits_total = nullif(p_doc->>'visits', '')::int, agreement_id = ag,
      status = coalesce(nullif(p_doc->>'status', ''), 'active'), notes = nullif(btrim(p_doc->>'notes'), '') where id = v and company_id = p_company;
    if not found then raise exception 'العقد غير موجود'; end if;
  end if;
  return v;
end $$;
-- what is left of a contract (null = no limit)
create or replace function public.cs_contract_left(p_contract uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.cs_contracts; ut numeric; uh numeric; uv numeric;
begin
  select * into c from public.cs_contracts where id = p_contract;
  if not found or not public.cs_agent(c.company_id) then return null; end if;
  select coalesce(sum(qty) filter (where kind = 'ticket'), 0), coalesce(sum(qty) filter (where kind = 'hours'), 0), coalesce(sum(qty) filter (where kind = 'visit'), 0)
    into ut, uh, uv from public.cs_contract_usage where contract_id = c.id;
  return jsonb_build_object('no', c.no, 'name', c.name, 'status', c.status, 'starts', c.starts, 'ends', c.ends,
    'live', c.status = 'active' and public.riyadh_today() between c.starts and coalesce(c.ends, 'infinity'::date),
    'tickets', jsonb_build_object('used', ut, 'total', c.tickets_total, 'left', c.tickets_total - ut),
    'hours', jsonb_build_object('used', uh, 'total', c.hours_total, 'left', c.hours_total - uh),
    'visits', jsonb_build_object('used', uv, 'total', c.visits_total, 'left', c.visits_total - uv));
end $$;

/* ================= 18. RMA and repair ================= */
create or replace function public.cs_rma_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; tk public.service_tickets; tid uuid := nullif(p_doc->>'ticket', '')::uuid; par uuid := nullif(p_doc->>'party', '')::uuid;
  itm uuid := nullif(p_doc->>'item', '')::uuid; wh uuid := nullif(p_doc->>'warehouse', '')::uuid; wb uuid; r public.cs_rma;
begin
  if not public.cs_agent(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if tid is not null then
    select * into tk from public.service_tickets where id = tid and company_id = p_company;
    if not found or not public.cs_can_ticket(tid) then raise exception 'التذكرة غير موجودة'; end if;
    par := coalesce(par, tk.party_id); itm := coalesce(itm, tk.item_id);
  end if;
  if par is not null and not exists(select 1 from public.parties where id = par and company_id = p_company and kind = 'customer') then raise exception 'العميل غير موجود'; end if;
  if itm is not null and not exists(select 1 from public.items where id = itm and company_id = p_company) then raise exception 'الصنف غير موجود'; end if;
  if wh is not null then
    select branch_id into wb from public.warehouses where id = wh and company_id = p_company and active;
    if not found then raise exception 'المستودع غير موجود أو موقوف'; end if;
    if not public.wh_ok(wh) then raise exception 'غير مصرح بهذا المستودع' using errcode = '42501'; end if;
  end if;
  if v is null then
    insert into public.cs_rma(company_id, no, ticket_id, party_id, item_id, serial, qty, in_warranty, kind, fault, condition, warehouse_id, branch_id)
    values (p_company, public.next_doc_no(p_company, 'RMA'), tid, par, itm, coalesce(nullif(btrim(p_doc->>'serial'), ''), tk.serial), coalesce(nullif(p_doc->>'qty', '')::numeric, 1),
            coalesce((p_doc->>'in_warranty')::boolean, tk.warranty_until >= public.riyadh_today(), false), coalesce(nullif(p_doc->>'kind', ''), 'repair'),
            nullif(btrim(p_doc->>'fault'), ''), nullif(btrim(p_doc->>'condition'), ''), wh, wb) returning id into v;
    if tid is not null then insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (tid, p_company, 'rma', (select no from public.cs_rma where id = v)); end if;
  else
    select * into r from public.cs_rma where id = v and company_id = p_company;
    if not found then raise exception 'أمر الإرجاع غير موجود'; end if;
    if r.branch_id is not null and not public.branch_ok(p_company, r.branch_id) then raise exception 'غير مصرح بهذا الفرع' using errcode = '42501'; end if;
    if r.status in ('closed','rejected') then raise exception 'أُغلق أمر الإرجاع'; end if;
    update public.cs_rma set serial = coalesce(nullif(btrim(p_doc->>'serial'), ''), serial), kind = coalesce(nullif(p_doc->>'kind', ''), kind),
      in_warranty = coalesce((p_doc->>'in_warranty')::boolean, in_warranty), fault = coalesce(nullif(btrim(p_doc->>'fault'), ''), fault),
      condition = coalesce(nullif(btrim(p_doc->>'condition'), ''), condition), diagnosis = case when p_doc ? 'diagnosis' then nullif(btrim(p_doc->>'diagnosis'), '') else diagnosis end,
      warehouse_id = coalesce(wh, warehouse_id), branch_id = coalesce(wb, branch_id),
      labor_charge = coalesce(nullif(p_doc->>'labor', '')::numeric, labor_charge), updated_at = now() where id = v;
  end if;
  return v;
end $$;
-- the unit's journey: requested → received → in_repair → repaired | replaced → returned → closed (or rejected)
create or replace function public.cs_rma_move(p_rma uuid, p_status text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.cs_rma; ok boolean;
begin
  select * into r from public.cs_rma where id = p_rma;
  if not found or not public.cs_agent(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.branch_id is not null and not public.branch_ok(r.company_id, r.branch_id) then raise exception 'غير مصرح بهذا الفرع' using errcode = '42501'; end if;
  ok := case r.status when 'requested' then p_status in ('received','rejected') when 'received' then p_status in ('in_repair','replaced','returned','rejected')
          when 'in_repair' then p_status in ('repaired','replaced','rejected') when 'repaired' then p_status in ('returned')
          when 'replaced' then p_status in ('returned','closed') when 'returned' then p_status = 'closed' else false end;
  if not ok then raise exception 'لا يمكن نقل أمر الإرجاع من هذه الحالة إلى المطلوبة'; end if;
  if p_status = 'replaced' and r.replacement_ref is null then raise exception 'اصرف الوحدة البديلة من المخزون أولا'; end if;
  if p_status in ('repaired','rejected') and length(btrim(coalesce(p_note, r.resolution, ''))) < 3 then raise exception 'اكتب نتيجة الفحص أو الإصلاح'; end if;
  update public.cs_rma set status = p_status, updated_at = now(),
    received_at = case when p_status = 'received' then now() else received_at end,
    repaired_at = case when p_status in ('repaired','replaced') then now() else repaired_at end,
    returned_at = case when p_status = 'returned' then now() else returned_at end,
    resolution = coalesce(nullif(left(btrim(p_note), 3000), ''), resolution) where id = p_rma;
  if r.ticket_id is not null then
    insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (r.ticket_id, r.company_id, 'rma', r.no || ': ' || r.status || '→' || p_status);
  end if;
end $$;
-- a part on the repair: under warranty (or free) it leaves stock now at average cost (Dr 5130 / Cr 1300); billable parts wait for the repair invoice
create or replace function public.cs_rma_part(p_rma uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.cs_rma; it public.items; q numeric := (p_doc->>'qty')::numeric; w uuid; bill boolean := coalesce((p_doc->>'billable')::boolean, false); st record; v numeric; aid uuid := gen_random_uuid(); pid uuid;
begin
  select * into r from public.cs_rma where id = p_rma;
  if not found or not (public.fin_can(r.company_id, 'stock') or public.fin_can(r.company_id, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('received','in_repair') then raise exception 'تُضاف القطع بعد استلام الجهاز وأثناء الإصلاح'; end if;
  select * into it from public.items where id = (p_doc->>'item')::uuid and company_id = r.company_id and type = 'stock';
  if not found then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
  if it.track_serial then raise exception 'قطع الغيار ذات الأرقام التسلسلية تُصرف وحدةً بديلة'; end if;
  if q is null or q <= 0 then raise exception 'أدخل الكمية'; end if;
  w := public.wh_use(r.company_id, coalesce(nullif(p_doc->>'warehouse', ''), r.warehouse_id::text));
  if not public.wh_ok(w) then raise exception 'غير مصرح بهذا المستودع' using errcode = '42501'; end if;
  if public.wh_qty(it.id, w) < q then raise exception 'الكمية أكبر من الرصيد المتوفر في المستودع (%)', public.wh_qty(it.id, w); end if;
  if bill then
    insert into public.cs_rma_parts(rma_id, company_id, item_id, warehouse_id, qty, billable, price) values (p_rma, r.company_id, it.id, w, q, true, coalesce(nullif(p_doc->>'price', '')::numeric, it.sale_price, 0)) returning id into pid;
    return pid;
  end if;
  select * into st from public.stock_state(it.id);
  v := case when st.qty = q then st.value else round(q * st.avg_cost, 2) end;
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
  values (r.company_id, it.id, w, public.riyadh_today(), -q, -v, 'adjust', aid, 'قطع إصلاح ' || r.no);
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
    values (r.company_id, '5130', 'تكلفة الضمان والإصلاح', 'Warranty and repair cost', 'exp', '5000', false) on conflict do nothing;
  perform public.post_journal(r.company_id, public.riyadh_today(), 'قطع إصلاح ' || r.no || ' — ' || it.name, 'stock', aid,
    jsonb_build_array(jsonb_build_object('a', '5130', 'd', v, 'br', r.branch_id), jsonb_build_object('a', '1300', 'c', v, 'br', r.branch_id)));
  insert into public.cs_rma_parts(rma_id, company_id, item_id, warehouse_id, qty, billable, cost, ref) values (p_rma, r.company_id, it.id, w, q, false, v, aid) returning id into pid;
  update public.cs_rma set status = case when status = 'received' then 'in_repair' else status end, updated_at = now() where id = p_rma;
  return pid;
end $$;
create or replace function public.cs_rma_part_remove(p_part uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p public.cs_rma_parts;
begin
  select * into p from public.cs_rma_parts where id = p_part;
  if not found or not (public.fin_can(p.company_id, 'stock') or public.fin_can(p.company_id, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not p.billable or p.invoiced then raise exception 'صُرفت هذه القطعة من المخزون؛ أعدها بتسوية مخزون'; end if;
  delete from public.cs_rma_parts where id = p_part;
end $$;
-- a replacement unit out of stock to the customer (serial-tracked units leave with their serial); warranty cost Dr 5130 / Cr 1300
create or replace function public.cs_rma_replace(p_rma uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.cs_rma; it public.items; w uuid; st record; v numeric; aid uuid := gen_random_uuid(); sn text := nullif(btrim(p_doc->>'serial'), ''); q numeric;
begin
  select * into r from public.cs_rma where id = p_rma for update;
  if not found or not (public.fin_can(r.company_id, 'stock') or public.fin_can(r.company_id, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('received','in_repair') then raise exception 'يُصرف البديل بعد استلام الجهاز المعيب'; end if;
  if r.replacement_ref is not null then raise exception 'صُرف البديل من قبل'; end if;
  select * into it from public.items where id = coalesce(nullif(p_doc->>'item', '')::uuid, r.item_id) and company_id = r.company_id and type = 'stock';
  if not found then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
  q := r.qty;
  w := public.wh_use(r.company_id, coalesce(nullif(p_doc->>'warehouse', ''), r.warehouse_id::text));
  if not public.wh_ok(w) then raise exception 'غير مصرح بهذا المستودع' using errcode = '42501'; end if;
  if public.wh_qty(it.id, w) < q then raise exception 'الكمية أكبر من الرصيد المتوفر في المستودع (%)', public.wh_qty(it.id, w); end if;
  if it.track_serial then
    if sn is null then raise exception 'اكتب الرقم التسلسلي للوحدة البديلة'; end if;
    perform public.sn_out(r.company_id, it.id, q, jsonb_build_array(sn), 'rma', aid, public.riyadh_today());
  end if;
  select * into st from public.stock_state(it.id);
  v := case when st.qty = q then st.value else round(q * st.avg_cost, 2) end;
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
  values (r.company_id, it.id, w, public.riyadh_today(), -q, -v, 'adjust', aid, 'وحدة بديلة ' || r.no);
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
    values (r.company_id, '5130', 'تكلفة الضمان والإصلاح', 'Warranty and repair cost', 'exp', '5000', false) on conflict do nothing;
  perform public.post_journal(r.company_id, public.riyadh_today(), 'وحدة بديلة ' || r.no || ' — ' || it.name, 'stock', aid,
    jsonb_build_array(jsonb_build_object('a', '5130', 'd', v, 'br', r.branch_id), jsonb_build_object('a', '1300', 'c', v, 'br', r.branch_id)));
  update public.cs_rma set replacement_item_id = it.id, replacement_serial = sn, replacement_ref = aid, status = 'replaced', repaired_at = now(), kind = 'replace', updated_at = now() where id = p_rma;
  if r.ticket_id is not null then insert into public.cs_ticket_events(ticket_id, company_id, kind, detail) values (r.ticket_id, r.company_id, 'rma', r.no || ': replaced'); end if;
  return aid;
end $$;
-- the supplier's warranty claim (tracked; his credit note is recorded in purchases)
create or replace function public.cs_rma_vendor(p_rma uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r public.cs_rma; sup uuid := nullif(p_doc->>'supplier', '')::uuid;
begin
  select * into r from public.cs_rma where id = p_rma;
  if not found or not public.cs_agent(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if sup is not null and not exists(select 1 from public.parties where id = sup and company_id = r.company_id and kind = 'supplier') then raise exception 'المورد غير موجود'; end if;
  if coalesce(p_doc->>'status', 'none') not in ('none','draft','sent','accepted','rejected','credited') then raise exception 'حالة المطالبة غير صحيحة'; end if;
  if coalesce(p_doc->>'status', 'none') <> 'none' and coalesce(sup, r.supplier_id) is null then raise exception 'اختر المورد'; end if;
  update public.cs_rma set supplier_id = coalesce(sup, supplier_id), vendor_claim = coalesce(nullif(p_doc->>'status', ''), vendor_claim), vendor_ref = nullif(btrim(p_doc->>'ref'), ''),
    vendor_amount = nullif(p_doc->>'amount', '')::numeric, vendor_note = nullif(btrim(p_doc->>'note'), ''), updated_at = now() where id = p_rma;
end $$;
-- the repair invoice (out of warranty): billable parts (they leave stock through the invoice, at cost) + labour (service item REPAIR)
create or replace function public.cs_rma_invoice(p_rma uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.cs_rma; itm uuid; iid uuid; ln jsonb := '[]'::jsonb; p record; whs uuid;
begin
  select * into r from public.cs_rma where id = p_rma for update;
  if not found or not public.fin_can(r.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.invoice_id is not null then raise exception 'فُوتر أمر الإرجاع من قبل'; end if;
  if r.party_id is null then raise exception 'اختر العميل أولا'; end if;
  if (select count(distinct warehouse_id) from public.cs_rma_parts where rma_id = r.id and billable and not invoiced) > 1 then raise exception 'القطع المفوترة من مستودع واحد'; end if;
  for p in select x.*, i.name, i.vat_rate from public.cs_rma_parts x join public.items i on i.id = x.item_id where x.rma_id = r.id and x.billable and not x.invoiced loop
    whs := p.warehouse_id;
    ln := ln || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('item', p.item_id, 'qty', p.qty, 'price', coalesce(p.price, 0), 'vat', p.vat_rate, 'desc', p.name || ' — ' || r.no)));
  end loop;
  if r.labor_charge > 0 then
    insert into public.items(company_id, code, name, type, unit) values (r.company_id, 'REPAIR', 'أجور إصلاح وصيانة', 'service', 'خدمة') on conflict (company_id, code) do nothing;
    select id into itm from public.items where company_id = r.company_id and code = 'REPAIR';
    ln := ln || jsonb_build_array(jsonb_build_object('item', itm, 'qty', 1, 'price', r.labor_charge, 'desc', 'أجور إصلاح ' || r.no));
  end if;
  if jsonb_array_length(ln) = 0 then raise exception 'لا قطع مفوترة ولا أجور على أمر الإرجاع'; end if;
  iid := public.post_sales_invoice_wh(r.company_id, jsonb_strip_nulls(jsonb_build_object('party', r.party_id, 'date', public.riyadh_today(), 'warehouse', whs, 'lines', ln, 'note', 'أمر إرجاع وإصلاح ' || r.no)));
  update public.cs_rma_parts set invoiced = true, ref = iid where rma_id = r.id and billable and not invoiced;
  update public.cs_rma set invoice_id = iid, updated_at = now() where id = p_rma;
  return iid;
end $$;

/* ================= 19. complaints received through an authority ================= */
create or replace function public.cs_reg_save(p_company uuid, p_id uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; tid uuid := nullif(p_doc->>'ticket', '')::uuid; par uuid := nullif(p_doc->>'party', '')::uuid; ow uuid := nullif(p_doc->>'owner', '')::uuid;
  au text := coalesce(nullif(p_doc->>'authority', ''), 'moc'); rec date := coalesce(nullif(p_doc->>'received', '')::date, public.riyadh_today()); due date := nullif(p_doc->>'due', '')::date; dd int;
begin
  perform public.require_fin(p_company, 'sales');
  if tid is not null and not exists(select 1 from public.service_tickets where id = tid and company_id = p_company) then raise exception 'التذكرة غير موجودة'; end if;
  if par is not null and not exists(select 1 from public.parties where id = par and company_id = p_company and kind = 'customer') then raise exception 'العميل غير موجود'; end if;
  if ow is not null and not exists(select 1 from public.employees where id = ow and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  if rec > public.riyadh_today() then raise exception 'تاريخ الاستلام لا يكون في المستقبل'; end if;
  -- the company's own response period per authority (cs_settings.reg_due_days) fills the due date when it is left empty
  if due is null then dd := nullif((select s.reg_due_days->>au from public.cs_settings s where s.company_id = p_company), '')::int; if dd is not null then due := rec + dd; end if; end if;
  if coalesce(p_doc->>'status', 'open') in ('responded','closed') and length(btrim(coalesce(p_doc->>'response', ''))) < 3 then raise exception 'اكتب الرد المرسل للجهة'; end if;
  if v is null then
    insert into public.cs_reg_complaints(company_id, no, authority, authority_name, authority_ref, ticket_id, party_id, complainant, received_on, due_on, responded_on, status, outcome, compensation, summary, response, owner_emp)
    values (p_company, public.next_doc_no(p_company, 'RC'), au, nullif(btrim(p_doc->>'authority_name'), ''), nullif(btrim(p_doc->>'ref'), ''), tid, par, nullif(btrim(p_doc->>'complainant'), ''), rec, due,
            nullif(p_doc->>'responded', '')::date, coalesce(nullif(p_doc->>'status', ''), 'open'), coalesce(nullif(p_doc->>'outcome', ''), 'pending'), nullif(p_doc->>'compensation', '')::numeric,
            btrim(p_doc->>'summary'), nullif(btrim(p_doc->>'response'), ''), ow) returning id into v;
  else
    update public.cs_reg_complaints set authority = au, authority_name = nullif(btrim(p_doc->>'authority_name'), ''), authority_ref = nullif(btrim(p_doc->>'ref'), ''), ticket_id = tid, party_id = par,
      complainant = nullif(btrim(p_doc->>'complainant'), ''), received_on = rec, due_on = due, responded_on = nullif(p_doc->>'responded', '')::date,
      status = coalesce(nullif(p_doc->>'status', ''), 'open'), outcome = coalesce(nullif(p_doc->>'outcome', ''), 'pending'), compensation = nullif(p_doc->>'compensation', '')::numeric,
      summary = btrim(p_doc->>'summary'), response = nullif(btrim(p_doc->>'response'), ''), owner_emp = ow, updated_at = now() where id = v and company_id = p_company;
    if not found then raise exception 'الشكوى غير موجودة'; end if;
  end if;
  return v;
end $$;

/* ================= 20. the customer service dashboard ================= */
create or replace function public.cs_dashboard(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a timestamptz; b timestamptz; unit text; r jsonb;
begin
  perform public.require_fin(p_company, 'sales');
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 731 then raise exception 'اختر فترة صحيحة (سنتان على الأكثر)'; end if;
  a := p_from::timestamp at time zone 'Asia/Riyadh'; b := (p_to + 1)::timestamp at time zone 'Asia/Riyadh';
  unit := case when p_to - p_from <= 92 then 'day' else 'month' end;
  with t as (select x.* from public.service_tickets x where x.company_id = p_company and x.created_at >= a and x.created_at < b and x.merged_into is null),
       rs as (select x.*, (select count(*) from public.ticket_notes n where n.ticket_id = x.id and n.side = 'staff') as replies
                from public.service_tickets x where x.company_id = p_company and x.resolved_at >= a and x.resolved_at < b and x.merged_into is null),
       live as (select x.* from public.service_tickets x where x.company_id = p_company and x.status in ('new','open','waiting') and x.merged_into is null),
       cs as (select q.* from public.csat_requests q where q.company_id = p_company and q.ref_kind = 'ticket' and q.answered_at >= a and q.answered_at < b),
       np as (select q.* from public.csat_requests q where q.company_id = p_company and q.nps_at >= a and q.nps_at < b)
  select jsonb_build_object(
    'unit', unit,
    'created', (select count(*) from t), 'resolved', (select count(*) from rs), 'open_now', (select count(*) from live),
    'waiting_now', (select count(*) from live where status = 'waiting'),
    'aging', (select jsonb_build_object('d1', count(*) filter (where created_at > now() - interval '1 day'),
        'd3', count(*) filter (where created_at <= now() - interval '1 day' and created_at > now() - interval '3 days'),
        'd7', count(*) filter (where created_at <= now() - interval '3 days' and created_at > now() - interval '7 days'),
        'older', count(*) filter (where created_at <= now() - interval '7 days')) from live),
    'breached_now', (select count(*) from live where (first_reply_at is null and response_due < now()) or (paused_at is null and resolve_due < now())),
    'resp_met', (select round(100.0 * count(*) filter (where first_reply_at <= response_due) / nullif(count(*) filter (where first_reply_at is not null or response_due < now()), 0), 1) from t where response_due is not null),
    'resolve_met', (select round(100.0 * count(*) filter (where resolved_at <= resolve_due) / nullif(count(*), 0), 1) from rs where resolve_due is not null),
    'avg_first_h', (select round(avg(extract(epoch from first_reply_at - created_at)) / 3600, 1) from t where first_reply_at is not null),
    'avg_resolve_h', (select round(avg(extract(epoch from resolved_at - created_at)) / 3600, 1) from rs),
    'median_resolve_h', (select round((percentile_cont(0.5) within group (order by extract(epoch from resolved_at - created_at)) / 3600)::numeric, 1) from rs),
    'fcr', (select round(100.0 * count(*) filter (where reopen_count = 0 and replies <= 1) / nullif(count(*), 0), 1) from rs),
    'reopen_rate', (select round(100.0 * count(*) filter (where reopen_count > 0) / nullif(count(*), 0), 1) from rs),
    'by_source', (select coalesce(jsonb_object_agg(source, n), '{}'::jsonb) from (select source, count(*) n from t group by 1) z),
    'by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}'::jsonb) from (select kind, count(*) n from t group by 1) z),
    'by_priority', (select coalesce(jsonb_object_agg(priority, n), '{}'::jsonb) from (select priority, count(*) n from t group by 1) z),
    'by_category', (select coalesce(jsonb_agg(jsonb_build_object('name', c.name, 'name_en', c.name_en, 'n', z.n) order by z.n desc), '[]'::jsonb)
        from (select category_id, count(*) n from t where category_id is not null group by 1 order by 2 desc limit 10) z join public.cs_categories c on c.id = z.category_id),
    'trend', (select coalesce(jsonb_agg(jsonb_build_object('d', g.d, 'c', coalesce(cr.n, 0), 'r', coalesce(rv.n, 0)) order by g.d), '[]'::jsonb)
        from (select generate_series(date_trunc(unit, p_from::timestamp), date_trunc(unit, p_to::timestamp), ('1 ' || unit)::interval)::date d) g
        left join (select date_trunc(unit, created_at at time zone 'Asia/Riyadh')::date d, count(*) n from t group by 1) cr on cr.d = g.d
        left join (select date_trunc(unit, resolved_at at time zone 'Asia/Riyadh')::date d, count(*) n from rs group by 1) rv on rv.d = g.d),
    'agents', (select coalesce(jsonb_agg(jsonb_build_object('emp', z.emp, 'name', e.full_name, 'name_en', e.full_name_en, 'assigned', z.assigned, 'resolved', z.resolved, 'open', z.open,
        'avg_h', z.avg_h, 'met', z.met, 'csat', z.csat) order by z.resolved desc, z.assigned desc), '[]'::jsonb)
        from (select u.emp, (select count(*) from t where t.assigned_to = u.emp) assigned, (select count(*) from rs where rs.assigned_to = u.emp) resolved,
                     (select count(*) from live where live.assigned_to = u.emp) open,
                     (select round(avg(extract(epoch from rs.resolved_at - rs.created_at)) / 3600, 1) from rs where rs.assigned_to = u.emp) avg_h,
                     (select round(100.0 * count(*) filter (where rs.resolved_at <= rs.resolve_due) / nullif(count(*) filter (where rs.resolve_due is not null), 0), 1) from rs where rs.assigned_to = u.emp) met,
                     (select round(avg(cs.score), 2) from cs join public.service_tickets k on k.id = cs.ref_id where k.assigned_to = u.emp) csat
                from (select assigned_to emp from t where assigned_to is not null union select assigned_to from rs where assigned_to is not null union select assigned_to from live where assigned_to is not null) u) z
        join public.employees e on e.id = z.emp),
    'teams', (select coalesce(jsonb_agg(jsonb_build_object('name', m.name, 'name_en', m.name_en, 'open', (select count(*) from live where live.team_id = m.id),
        'created', (select count(*) from t where t.team_id = m.id),
        'breached', (select count(*) from live where live.team_id = m.id and ((first_reply_at is null and response_due < now()) or (paused_at is null and resolve_due < now()))))
        order by m.sort, m.name), '[]'::jsonb) from public.cs_teams m where m.company_id = p_company and m.active),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('name', i.name, 'code', i.code, 'n', z.n, 'complaints', z.c) order by z.n desc), '[]'::jsonb)
        from (select item_id, count(*) n, count(*) filter (where kind = 'complaint') c from t where item_id is not null group by 1 order by 2 desc limit 10) z join public.items i on i.id = z.item_id),
    'item_cats', (select coalesce(jsonb_agg(jsonb_build_object('name', z.cat, 'n', z.n) order by z.n desc), '[]'::jsonb)
        from (select coalesce(nullif(i.category, ''), '—') cat, count(*) n from t join public.items i on i.id = t.item_id group by 1 order by 2 desc limit 10) z),
    'root_causes', (select coalesce(jsonb_agg(jsonb_build_object('name', c.name, 'name_en', c.name_en, 'n', z.n) order by z.n desc), '[]'::jsonb)
        from (select root_cause_id, count(*) n from rs where root_cause_id is not null group by 1) z join public.cs_root_causes c on c.id = z.root_cause_id),
    'csat', (select jsonb_build_object('answers', count(*), 'avg', round(avg(score), 2), 'pct', round(100.0 * count(*) filter (where score >= 4) / nullif(count(*), 0), 1)) from cs),
    'nps', (select jsonb_build_object('answers', count(*), 'score', round(100.0 * (count(*) filter (where nps >= 9) - count(*) filter (where nps <= 6)) / nullif(count(*), 0), 0),
        'promoters', count(*) filter (where nps >= 9), 'passives', count(*) filter (where nps between 7 and 8), 'detractors', count(*) filter (where nps <= 6)) from np),
    'contracts_low', (select count(*) from public.cs_contracts c where c.company_id = p_company and c.status = 'active'
        and ((c.tickets_total is not null and (select coalesce(sum(qty), 0) from public.cs_contract_usage u where u.contract_id = c.id and u.kind = 'ticket') >= c.tickets_total * 0.8)
          or (c.hours_total is not null and (select coalesce(sum(qty), 0) from public.cs_contract_usage u where u.contract_id = c.id and u.kind = 'hours') >= c.hours_total * 0.8)
          or (c.visits_total is not null and (select coalesce(sum(qty), 0) from public.cs_contract_usage u where u.contract_id = c.id and u.kind = 'visit') >= c.visits_total * 0.8))),
    'rma_open', (select count(*) from public.cs_rma m where m.company_id = p_company and m.status not in ('closed','rejected','returned'))
  ) into r;
  return r;
end $$;

/* ================= 21. grants ================= */
revoke all on function public.cs_agent(uuid), public.cs_my_team_ids(), public.cs_agent_cos(), public.cs_can_ticket(uuid), public.cs_add_work(uuid, timestamptz, numeric),
  public.cs_work_secs(uuid, timestamptz, timestamptz), public.cs_render(text, jsonb), public.cs_norm(text), public.cs_sla_calc(public.service_tickets),
  public.cs_route_team(public.service_tickets), public.cs_pick_agent(public.service_tickets), public.cs_ticket_biu(), public.cs_ticket_aiu(), public.cs_note_customer(),
  public.cs_field_visit(), public.cs_fields_clean(jsonb), public.cs_custom_check(uuid, jsonb), public.cs_run_co(uuid), public.cs_sweep(),
  public.cs_kb_find(uuid, text, boolean, int) from public, anon, authenticated;
-- the read policies call these as the signed-in user
grant execute on function public.cs_my_team_ids(), public.cs_agent_cos() to authenticated;
revoke all on function public.cs_me(uuid), public.cs_ticket_parties(uuid), public.cs_people(uuid), public.cs_settings_set(uuid, jsonb), public.cs_help_set(uuid, boolean, text, boolean), public.cs_category_save(uuid, uuid, jsonb),
  public.cs_root_cause_save(uuid, uuid, text, text, boolean), public.cs_team_save(uuid, uuid, jsonb), public.cs_sla_save(uuid, uuid, jsonb), public.cs_sla_reapply(uuid),
  public.cs_esc_save(uuid, uuid, jsonb), public.cs_macro_save(uuid, uuid, jsonb), public.ticket_save(uuid, uuid, jsonb), public.ticket_note(uuid, text, boolean),
  public.cs_macro_apply(uuid, uuid, text), public.cs_ticket_time(uuid, numeric, text), public.cs_ticket_merge(uuid, uuid), public.cs_ticket_link(uuid, uuid),
  public.cs_problem_save(uuid, uuid, jsonb), public.cs_ticket_problem(uuid, uuid), public.cs_problem_resolve(uuid, text, boolean), public.cs_run(uuid), public.cs_alerts(uuid),
  public.cs_kb_save(uuid, uuid, jsonb), public.cs_kb_search(uuid, text), public.cs_kb_link(uuid, uuid, boolean), public.cs_csat_followup(uuid, text),
  public.cs_contract_save(uuid, uuid, jsonb), public.cs_contract_left(uuid), public.cs_rma_save(uuid, uuid, jsonb), public.cs_rma_move(uuid, text, text),
  public.cs_rma_part(uuid, jsonb), public.cs_rma_part_remove(uuid), public.cs_rma_replace(uuid, jsonb), public.cs_rma_vendor(uuid, jsonb), public.cs_rma_invoice(uuid),
  public.cs_reg_save(uuid, uuid, jsonb), public.cs_dashboard(uuid, date, date) from public, anon;
grant execute on function public.cs_me(uuid), public.cs_ticket_parties(uuid), public.cs_people(uuid), public.cs_settings_set(uuid, jsonb), public.cs_help_set(uuid, boolean, text, boolean), public.cs_category_save(uuid, uuid, jsonb),
  public.cs_root_cause_save(uuid, uuid, text, text, boolean), public.cs_team_save(uuid, uuid, jsonb), public.cs_sla_save(uuid, uuid, jsonb), public.cs_sla_reapply(uuid),
  public.cs_esc_save(uuid, uuid, jsonb), public.cs_macro_save(uuid, uuid, jsonb), public.ticket_save(uuid, uuid, jsonb), public.ticket_note(uuid, text, boolean),
  public.cs_macro_apply(uuid, uuid, text), public.cs_ticket_time(uuid, numeric, text), public.cs_ticket_merge(uuid, uuid), public.cs_ticket_link(uuid, uuid),
  public.cs_problem_save(uuid, uuid, jsonb), public.cs_ticket_problem(uuid, uuid), public.cs_problem_resolve(uuid, text, boolean), public.cs_run(uuid), public.cs_alerts(uuid),
  public.cs_kb_save(uuid, uuid, jsonb), public.cs_kb_search(uuid, text), public.cs_kb_link(uuid, uuid, boolean), public.cs_csat_followup(uuid, text),
  public.cs_contract_save(uuid, uuid, jsonb), public.cs_contract_left(uuid), public.cs_rma_save(uuid, uuid, jsonb), public.cs_rma_move(uuid, text, text),
  public.cs_rma_part(uuid, jsonb), public.cs_rma_part_remove(uuid), public.cs_rma_replace(uuid, jsonb), public.cs_rma_vendor(uuid, jsonb), public.cs_rma_invoice(uuid),
  public.cs_reg_save(uuid, uuid, jsonb), public.cs_dashboard(uuid, date, date) to authenticated;
-- anon: the public help page, the portal's suggestions / replies, the rating link's NPS
revoke all on function public.cs_help_view(text, text), public.cs_help_article(text, uuid), public.cs_help_vote(text, uuid, boolean), public.cs_portal_suggest(text, text),
  public.cs_portal_article(text, uuid), public.cs_portal_reply(text, text, text), public.portal_tickets(text), public.csat_view(text), public.csat_nps(text, int) from public;
grant execute on function public.cs_help_view(text, text), public.cs_help_article(text, uuid), public.cs_help_vote(text, uuid, boolean), public.cs_portal_suggest(text, text),
  public.cs_portal_article(text, uuid), public.cs_portal_reply(text, text, text), public.portal_tickets(text), public.csat_view(text), public.csat_nps(text, int) to anon, authenticated;

-- open tickets of today take a target from the company's response time
select set_config('waad.cs_recalc', '1', false);
update public.service_tickets set updated_at = updated_at where status in ('new','open','waiting') and response_due is null;
select set_config('waad.cs_recalc', '', false);
notify pgrst, 'reload schema';
