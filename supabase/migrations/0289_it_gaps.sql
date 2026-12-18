-- 0289: «تقنية المعلومات» made a complete IT department (owner's request 2026-12-18 after the department review: «IT very thin»).
-- Built on 0225 / 0232 / 0237 / 0242 (same team rule it_cos(), same tables extended, nothing duplicated):
--   service desk  — priority from impact × urgency (the company's matrix), first-response and resolution targets with the clock stopped
--                   while waiting for the requester, escalation at 75 % / 100 % to the group lead, support groups with round-robin or
--                   least-load assignment, on-call rota (urgent tickets outside working hours go to the person on call), attachments,
--                   rating (CSAT) and reopening by the requester, e-mail to ticket (same read-only IMAP job as customer service),
--                   dynamic request forms with an approval chain, access granted on completion (temporary access ends by itself),
--                   knowledge base with self-service search, major incidents with a status notice to every employee;
--   assets        — CMDB items and their dependencies (impact map), the whole device life (order/receipt from a purchase order,
--                   hand-over signed by the employee, return, repair, maintenance cost, disposal with a data-wipe certificate,
--                   periodic count by barcode), one device = the IT row + the HR custody + the finance fixed asset,
--                   licence compliance (licence types, installs imported from the customer's own tools, unused seats),
--                   endpoint compliance (encryption, antivirus, patches; imported from the customer's MDM), certificates and domains;
--   governance    — systems with access levels, access review campaigns decided by each manager (Waad's own users included),
--                   segregation-of-duties rules, security incidents (contain → eradicate → recover → lessons), vulnerabilities
--                   (imported scan reports), a controls register for NCA ECC or any framework (the control text is entered or
--                   imported by the company — Waad does not carry the official text), backup / DR register with restore tests;
--   planning      — IT vendors linked to suppliers and contracts with ratings, IT budget vs plan vs the books, cost per department,
--                   change advisory board (several approvers), freeze windows, conflicts on the same item, post-implementation review;
--   reporting     — dashboard (volume, first response, first-contact resolution, CSAT, technicians, changes, asset age, cost),
--                   and every change to IT registers goes to the audit log (audit_trigger) with a history view.
-- Every figure here (targets, matrix, review days, patch days, vulnerability days, notification hours) is the company's own setting
-- with a sensible default, not a legal rule. The data-breach notification deadline is left empty until the company enters the figure
-- from the official source (to verify: PDPL implementing regulation / NCA).

/* ===================== 0. settings and small helpers ===================== */
alter table public.it_settings add column if not exists matrix jsonb not null default
  '{"high":{"high":"urgent","medium":"high","low":"normal"},"medium":{"high":"high","medium":"normal","low":"low"},"low":{"high":"normal","medium":"low","low":"low"}}';
alter table public.it_settings add column if not exists res_hours jsonb not null default '{"urgent":4,"high":24,"normal":72,"low":120}';
alter table public.it_settings add column if not exists resp_hours jsonb not null default '{"urgent":0.5,"high":2,"normal":8,"low":24}';
alter table public.it_settings add column if not exists esc_pct int not null default 75;
alter table public.it_settings add column if not exists esc_user uuid;
alter table public.it_settings add column if not exists reopen_days int not null default 7;
alter table public.it_settings add column if not exists oncall_urgent boolean not null default true;
alter table public.it_settings add column if not exists replace_years int not null default 4;
alter table public.it_settings add column if not exists patch_days int not null default 30;
alter table public.it_settings add column if not exists vuln_days jsonb not null default '{"critical":15,"high":30,"medium":90,"low":180,"info":365}';
alter table public.it_settings add column if not exists breach_hours int;
alter table public.it_settings add column if not exists cab_normal int not null default 1;
alter table public.it_settings add column if not exists cab_high int not null default 1;
alter table public.it_settings add column if not exists sign_handover boolean not null default true;
alter table public.it_settings drop constraint if exists it_settings_more_check;
alter table public.it_settings add constraint it_settings_more_check check (esc_pct between 50 and 95 and reopen_days between 1 and 60 and replace_years between 1 and 15
  and patch_days between 1 and 365 and (breach_hours is null or breach_hours between 1 and 720) and cab_normal between 1 and 5 and cab_high between 1 and 5
  and jsonb_typeof(matrix) = 'object' and jsonb_typeof(res_hours) = 'object' and jsonb_typeof(resp_hours) = 'object' and jsonb_typeof(vuln_days) = 'object');

-- the priority from impact × urgency (a pure rule: the company's matrix, else the usual ITIL matrix)
create or replace function public.it_priority(p_matrix jsonb, p_impact text, p_urgency text) returns text language sql immutable set search_path = public as $$
  select coalesce(case when p_matrix->p_impact->>p_urgency in ('low','normal','high','urgent') then p_matrix->p_impact->>p_urgency end,
                  ('{"high":{"high":"urgent","medium":"high","low":"normal"},"medium":{"high":"high","medium":"normal","low":"low"},"low":{"high":"normal","medium":"low","low":"low"}}'::jsonb)->p_impact->>p_urgency,
                  'normal')
$$;
-- target hours for a priority: 'res' (resolution) or 'resp' (first response); the company's figures, else the defaults
create or replace function public.it_target_h(p_company uuid, p_kind text, p_priority text) returns numeric language sql stable security definer set search_path = public as $$
  select greatest(0.25, least(2000, coalesce(
    (select case when p_kind = 'resp' then s.resp_hours else s.res_hours end ->> p_priority from public.it_settings s where s.company_id = p_company)::numeric,
    (case when p_kind = 'resp' then '{"urgent":0.5,"high":2,"normal":8,"low":24}'::jsonb else '{"urgent":4,"high":24,"normal":72,"low":120}'::jsonb end ->> p_priority)::numeric, 72)))
$$;
create or replace function public.it_matrix(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select (select matrix from public.it_settings where company_id = p_company)
$$;
-- is this user on the IT side of the company (owner / admin / IT team) — without relying on the caller (used in triggers and jobs)
create or replace function public.it_is_team(p_company uuid, p_user uuid) returns boolean language sql stable security definer set search_path = public as $$
  select p_user is not null and (exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user
             and (m.role in ('owner','admin') or coalesce(m.extra_roles, '{}') && array['owner','admin']))
          or exists(select 1 from public.it_team t where t.company_id = p_company and t.user_id = p_user))
$$;
create or replace function public.it_need(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if p_company is null or p_company not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;
create or replace function public.it_user_name(p_company uuid, p_user uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce(e.full_name, u.email) from public.members m join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id
   where m.company_id = p_company and m.user_id = p_user
$$;
create or replace function public.it_owner(p_company uuid) returns uuid language sql stable security definer set search_path = public as $$
  select user_id from public.members where company_id = p_company and role = 'owner' order by created_at limit 1
$$;
create or replace function public.it_emp_user(p_company uuid, p_emp uuid) returns uuid language sql stable security definer set search_path = public as $$
  select user_id from public.members where company_id = p_company and employee_id = p_emp and p_emp is not null limit 1
$$;
-- inside the company's working hours? (the IT settings' day and work days, public holidays; Riyadh time)
create or replace function public.it_in_hours(p_company uuid, p_at timestamptz) returns boolean language plpgsql stable security definer set search_path = public as $$
declare st public.it_settings; t timestamp := p_at at time zone 'Asia/Riyadh';
begin
  select * into st from public.it_settings where company_id = p_company;
  if exists(select 1 from public.holidays h where h.company_id = p_company and h.day = t::date) then return false; end if;
  return extract(dow from t)::int = any(coalesce(st.work_days, '{0,1,2,3,4}')) and t::time >= coalesce(st.day_start, '08:00') and t::time < coalesce(st.day_end, '17:00');
end $$;

/* ===================== 1. tickets: triage, SLA, groups, on-call, rating ===================== */
create table if not exists public.it_groups (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  lead_user uuid references auth.users(id) on delete set null,
  method text not null default 'round_robin' check (method in ('manual','round_robin','load')),
  categories text[] not null default '{}',
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create table if not exists public.it_group_members (
  group_id uuid not null references public.it_groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  last_at timestamptz,
  primary key (group_id, user_id)
);
create index if not exists it_groups_co on public.it_groups(company_id);
create index if not exists it_group_members_co on public.it_group_members(company_id);
create index if not exists it_group_members_u on public.it_group_members(user_id);
create index if not exists it_groups_lead on public.it_groups(lead_user);

create table if not exists public.it_oncall (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  group_id uuid references public.it_groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  starts_at timestamptz not null, ends_at timestamptz not null,
  note text check (length(note) <= 300),
  created_at timestamptz not null default now(),
  check (ends_at > starts_at and ends_at <= starts_at + interval '31 days')
);
create index if not exists it_oncall_co on public.it_oncall(company_id, starts_at);
create index if not exists it_oncall_g on public.it_oncall(group_id);
create index if not exists it_oncall_u on public.it_oncall(user_id);

alter table public.it_tickets add column if not exists impact text not null default 'low';
alter table public.it_tickets add column if not exists urgency text not null default 'medium';
alter table public.it_tickets add column if not exists group_id uuid references public.it_groups(id) on delete set null;
alter table public.it_tickets add column if not exists response_due_at timestamptz;
alter table public.it_tickets add column if not exists first_response_at timestamptz;
alter table public.it_tickets add column if not exists paused_at timestamptz;
alter table public.it_tickets add column if not exists paused_secs int not null default 0;
alter table public.it_tickets add column if not exists esc_level int not null default 0;
alter table public.it_tickets add column if not exists reopened int not null default 0;
alter table public.it_tickets add column if not exists csat int;
alter table public.it_tickets add column if not exists csat_note text;
alter table public.it_tickets add column if not exists csat_at timestamptz;
alter table public.it_tickets add column if not exists major_id uuid;
alter table public.it_tickets add column if not exists ci_id uuid;
alter table public.it_tickets add column if not exists kb_id uuid;
alter table public.it_tickets add column if not exists source text not null default 'portal';
alter table public.it_tickets add column if not exists from_email text;
alter table public.it_tickets add column if not exists form jsonb;
alter table public.it_tickets add column if not exists approval_chain text[];
alter table public.it_tickets add column if not exists approval_step int;
alter table public.it_tickets add column if not exists oncall_user uuid;
alter table public.it_tickets drop constraint if exists it_tickets_more_check;
alter table public.it_tickets add constraint it_tickets_more_check check (impact in ('low','medium','high') and urgency in ('low','medium','high')
  and (csat is null or csat between 1 and 5) and (csat_note is null or length(csat_note) <= 1000) and source in ('portal','email','system','catalog','phone','major')
  and (from_email is null or length(from_email) <= 200) and (form is null or (jsonb_typeof(form) = 'object' and length(form::text) <= 8000)) and esc_level between 0 and 2);
create index if not exists it_tickets_group on public.it_tickets(group_id);
create index if not exists it_tickets_assignee on public.it_tickets(assignee) where status in ('open','in_progress','waiting');
create index if not exists it_tickets_major on public.it_tickets(major_id);
create index if not exists it_tickets_ci on public.it_tickets(ci_id);
create index if not exists it_tickets_kb on public.it_tickets(kb_id);
create index if not exists it_tickets_oncall on public.it_tickets(oncall_user);

create table if not exists public.it_pages (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  ticket_id uuid not null references public.it_tickets(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  paged_at timestamptz not null default now(), acked_at timestamptz
);
create index if not exists it_pages_u on public.it_pages(user_id) where acked_at is null;
create index if not exists it_pages_co on public.it_pages(company_id);
create index if not exists it_pages_t on public.it_pages(ticket_id);
create table if not exists public.it_escalations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  ticket_id uuid not null references public.it_tickets(id) on delete cascade,
  level int not null check (level in (1, 2)),
  to_user uuid references auth.users(id) on delete set null,
  at timestamptz not null default now(), seen_at timestamptz
);
create index if not exists it_escalations_co on public.it_escalations(company_id, at desc);
create index if not exists it_escalations_t on public.it_escalations(ticket_id);
create index if not exists it_escalations_u on public.it_escalations(to_user) where seen_at is null;

-- the person on call now (for a group, else anyone on the company's rota)
create or replace function public.it_oncall_now(p_company uuid, p_group uuid) returns uuid language sql stable security definer set search_path = public as $$
  select o.user_id from public.it_oncall o where o.company_id = p_company and now() >= o.starts_at and now() < o.ends_at
   order by (o.group_id is not distinct from p_group) desc, (o.group_id is null) desc, o.starts_at desc limit 1
$$;

-- routing: the group from the category, then the person (round robin / least load), urgent outside hours → on call
create or replace function public.it_route_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare u uuid; meth text;
begin
  if not ((tg_op = 'INSERT' and new.status = 'open') or (tg_op = 'UPDATE' and old.status = 'pending_approval' and new.status = 'open')) then return new; end if;
  if new.group_id is null then
    select g.id into new.group_id from public.it_groups g where g.company_id = new.company_id and g.active and new.category = any(g.categories) order by g.name limit 1;
  end if;
  if new.assignee is null then
    if new.priority = 'urgent' and coalesce((select oncall_urgent from public.it_settings where company_id = new.company_id), true) and not public.it_in_hours(new.company_id, now()) then
      u := public.it_oncall_now(new.company_id, new.group_id);
      if u is not null then new.assignee := u; new.oncall_user := u; end if;
    end if;
    if new.assignee is null and new.group_id is not null then
      select method into meth from public.it_groups where id = new.group_id;
      if meth = 'round_robin' then
        select gm.user_id into u from public.it_group_members gm where gm.group_id = new.group_id order by gm.last_at nulls first, gm.user_id limit 1;
      elsif meth = 'load' then
        select gm.user_id into u from public.it_group_members gm where gm.group_id = new.group_id
         order by (select count(*) from public.it_tickets t where t.company_id = new.company_id and t.assignee = gm.user_id and t.status in ('open','in_progress','waiting')), gm.last_at nulls first, gm.user_id limit 1;
      end if;
      if u is not null then new.assignee := u; update public.it_group_members set last_at = now() where group_id = new.group_id and user_id = u; end if;
    end if;
    if new.assignee is not null then new.assignee_name := public.it_user_name(new.company_id, new.assignee); end if;
  end if;
  return new;
end $$;
drop trigger if exists it_route_trg on public.it_tickets;
create trigger it_route_trg before insert or update of status on public.it_tickets for each row execute function public.it_route_trg();

-- the service-level clock: paused while waiting for the requester, first response, reopening, re-triage
create or replace function public.it_sla_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare d interval;
begin
  if new.status = 'waiting' and old.status <> 'waiting' then new.paused_at := now(); end if;
  if old.status = 'waiting' and new.status <> 'waiting' and old.paused_at is not null then
    d := now() - old.paused_at;
    new.paused_secs := old.paused_secs + extract(epoch from d)::int; new.paused_at := null;
    new.due_at := new.due_at + d;
    if new.first_response_at is null and new.response_due_at is not null then new.response_due_at := new.response_due_at + d; end if;
  end if;
  if new.first_response_at is null and old.status = 'open' and new.status in ('in_progress','waiting','resolved','closed') and public.it_is_team(new.company_id, (select auth.uid())) then
    new.first_response_at := now();
  end if;
  if old.status = 'pending_approval' and new.status = 'open' then
    new.response_due_at := public.it_add_work(new.company_id, now(), public.it_target_h(new.company_id, 'resp', new.priority));
  end if;
  if old.status in ('resolved','closed') and new.status in ('open','in_progress','waiting') then
    new.reopened := old.reopened + 1; new.resolved_at := null; new.csat := null; new.csat_note := null; new.csat_at := null;
  end if;
  if (new.impact, new.urgency) is distinct from (old.impact, old.urgency) then
    new.priority := public.it_priority(public.it_matrix(new.company_id), new.impact, new.urgency);
    new.due_at := public.it_add_work(new.company_id, new.created_at, public.it_target_h(new.company_id, 'res', new.priority)) + make_interval(secs => new.paused_secs);
    new.response_due_at := case when new.first_response_at is null then public.it_add_work(new.company_id, new.created_at, public.it_target_h(new.company_id, 'resp', new.priority)) else new.response_due_at end;
    new.esc_level := 0;
  end if;
  return new;
end $$;
drop trigger if exists it_sla_trg on public.it_tickets;
create trigger it_sla_trg before update on public.it_tickets for each row execute function public.it_sla_trg();

-- a page to the person on call
create or replace function public.it_page_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.oncall_user is not null and (tg_op = 'INSERT' or old.oncall_user is distinct from new.oncall_user) then
    insert into public.it_pages(company_id, ticket_id, user_id) values (new.company_id, new.id, new.oncall_user);
  end if;
  return null;
end $$;
drop trigger if exists it_page_trg on public.it_tickets;
create trigger it_page_trg after insert or update of oncall_user on public.it_tickets for each row execute function public.it_page_trg();

-- the IT team's first note is the first response too
create or replace function public.it_note_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare t public.it_tickets;
begin
  select * into t from public.it_tickets where id = new.ticket_id;
  if t.first_response_at is null and new.by_user is distinct from t.requester and public.it_is_team(t.company_id, new.by_user) then
    update public.it_tickets set first_response_at = now() where id = t.id and first_response_at is null;
  end if;
  return null;
end $$;
drop trigger if exists it_note_trg on public.it_ticket_notes;
create trigger it_note_trg after insert on public.it_ticket_notes for each row execute function public.it_note_trg();

-- a new ticket from any member: who is affected (impact) and how much it stops the work (urgency) → priority by the matrix
create or replace function public.it_ticket_new(p_company uuid, p_category text, p_impact text, p_urgency text, p_subject text, p_body text,
  p_asset uuid default null, p_ci uuid default null, p_kb uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare id uuid; pr text;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_impact, '') not in ('low','medium','high') or coalesce(p_urgency, '') not in ('low','medium','high') then raise exception 'اختر من المتأثر ومدى توقف العمل'; end if;
  if coalesce(p_category, '') not in ('hardware','software','access','network','email','printer','other','request') then raise exception 'اختر نوع الطلب'; end if;
  if p_asset is not null and not exists(select 1 from public.it_assets a where a.id = p_asset and a.company_id = p_company) then raise exception 'الجهاز ليس في منشأتك'; end if;
  if p_ci is not null and not exists(select 1 from public.it_cis c where c.id = p_ci and c.company_id = p_company) then raise exception 'الخدمة ليست في منشأتك'; end if;
  if p_kb is not null and not exists(select 1 from public.it_kb k where k.id = p_kb and k.company_id = p_company) then p_kb := null; end if;
  if (select count(*) from public.it_tickets t where t.company_id = p_company and t.requester = (select auth.uid()) and t.created_at > now() - interval '1 hour') >= 30 then
    raise exception 'طلبات كثيرة خلال ساعة، حاول لاحقا'; end if;
  pr := public.it_priority(public.it_matrix(p_company), p_impact, p_urgency);
  insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, impact, urgency, priority, subject, body, asset_id, ci_id, kb_id, source, due_at, response_due_at)
  values (p_company, public.next_doc_no(p_company, 'IT'), (select auth.uid()), public.signer_name(p_company), public.my_employee(p_company), p_category, p_impact, p_urgency, pr,
          btrim(p_subject), nullif(btrim(coalesce(p_body, '')), ''), p_asset, p_ci, p_kb, 'portal',
          now() + make_interval(secs => public.it_target_h(p_company, 'res', pr) * 3600), public.it_add_work(p_company, now(), public.it_target_h(p_company, 'resp', pr)))
  returning it_tickets.id into id;
  return id;
end $$;

-- the first version (0225) stays for older screens: the priority it is given maps to impact × urgency, targets from the settings
create or replace function public.it_ticket_open(p_company uuid, p_category text, p_priority text, p_subject text, p_body text, p_asset uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare id uuid; pr text := coalesce(p_priority, 'normal');
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr not in ('low','normal','high','urgent') then pr := 'normal'; end if;
  if p_asset is not null and not exists(select 1 from public.it_assets a where a.id = p_asset and a.company_id = p_company) then raise exception 'الجهاز ليس في منشأتك'; end if;
  insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, impact, urgency, priority, subject, body, asset_id, due_at, response_due_at)
  values (p_company, public.next_doc_no(p_company, 'IT'), (select auth.uid()), public.signer_name(p_company), public.my_employee(p_company), p_category,
          case pr when 'urgent' then 'high' when 'high' then 'medium' when 'low' then 'low' else 'medium' end,
          case pr when 'urgent' then 'high' when 'high' then 'high' else 'medium' end, pr,
          btrim(p_subject), nullif(btrim(coalesce(p_body, '')), ''), p_asset,
          now() + make_interval(secs => public.it_target_h(p_company, 'res', pr) * 3600), public.it_add_work(p_company, now(), public.it_target_h(p_company, 'resp', pr)))
  returning it_tickets.id into id;
  return id;
end $$;

-- the IT team re-triages: impact, urgency (→ priority and targets), group, service, category
create or replace function public.it_ticket_triage(p_id uuid, p_impact text, p_urgency text, p_group uuid default null, p_ci uuid default null, p_category text default null) returns void
language plpgsql security definer set search_path = public as $$
declare t public.it_tickets;
begin
  select * into t from public.it_tickets where id = p_id;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(t.company_id);
  if coalesce(p_impact, '') not in ('low','medium','high') or coalesce(p_urgency, '') not in ('low','medium','high') then raise exception 'اختر الأثر والإلحاح'; end if;
  if p_group is not null and not exists(select 1 from public.it_groups g where g.id = p_group and g.company_id = t.company_id) then raise exception 'المجموعة ليست في منشأتك'; end if;
  if p_ci is not null and not exists(select 1 from public.it_cis c where c.id = p_ci and c.company_id = t.company_id) then raise exception 'العنصر ليس في منشأتك'; end if;
  if p_category is not null and p_category not in ('hardware','software','access','network','email','printer','other','request','onboarding','offboarding') then raise exception 'نوع غير معروف'; end if;
  update public.it_tickets set impact = p_impact, urgency = p_urgency, group_id = p_group, ci_id = p_ci, category = coalesce(p_category, category) where id = p_id;
end $$;

-- the team moves a ticket; the requester only accepts (closes) — reopening needs a reason (it_ticket_reopen)
create or replace function public.it_ticket_update(p_id uuid, p_status text, p_assignee uuid default null, p_resolution text default null) returns void
language plpgsql security definer set search_path = public as $$
declare t public.it_tickets; team boolean;
begin
  select * into t from public.it_tickets where id = p_id;
  if not found then raise exception 'غير موجود'; end if;
  team := t.company_id in (select public.it_cos());
  if not team and not (t.requester = (select auth.uid()) and p_status in ('closed','open')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not team and p_status = 'open' and t.status in ('resolved','closed') then raise exception 'لإعادة فتح الطلب اذكر السبب من «إعادة فتح الطلب»'; end if;
  if p_status not in ('pending_approval','rejected','open','in_progress','waiting','resolved','closed') then raise exception 'حالة غير معروفة'; end if;
  if team and p_status = 'resolved' and length(btrim(coalesce(p_resolution, t.resolution, ''))) < 3 then raise exception 'اكتب الحل قبل إغلاق الطلب'; end if;
  if p_assignee is not null and not exists(select 1 from public.members m where m.company_id = t.company_id and m.user_id = p_assignee) then raise exception 'المكلّف ليس في منشأتك'; end if;
  update public.it_tickets set status = p_status,
         assignee = case when team and p_assignee is not null then p_assignee else assignee end,
         assignee_name = case when team and p_assignee is not null then public.it_user_name(t.company_id, p_assignee) else assignee_name end,
         resolved_at = case when p_status in ('resolved','closed') then coalesce(resolved_at, now()) else null end,
         resolution = coalesce(nullif(btrim(coalesce(p_resolution, '')), ''), resolution)
   where id = p_id;
end $$;

-- the requester rates the solution (1–5) and so closes the ticket; a low rating says why
create or replace function public.it_ticket_rate(p_id uuid, p_score int, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare t public.it_tickets;
begin
  select * into t from public.it_tickets where id = p_id for update;
  if not found or t.requester is distinct from (select auth.uid()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status not in ('resolved','closed') then raise exception 'قيّم الطلب بعد حله'; end if;
  if t.csat is not null then raise exception 'قيّمت هذا الطلب من قبل'; end if;
  if p_score is null or p_score not between 1 and 5 then raise exception 'التقييم من 1 إلى 5'; end if;
  if p_score <= 2 and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ما الذي لم يعجبك'; end if;
  update public.it_tickets set csat = p_score, csat_note = nullif(left(btrim(coalesce(p_note, '')), 1000), ''), csat_at = now(), status = 'closed' where id = p_id;
end $$;

-- the requester reopens within the company's days when the solution did not work
create or replace function public.it_ticket_reopen(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.it_tickets; days int;
begin
  select * into t from public.it_tickets where id = p_id for update;
  if not found or t.requester is distinct from (select auth.uid()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status not in ('resolved','closed') then raise exception 'الطلب مفتوح'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب لماذا لم يُحل'; end if;
  days := coalesce((select reopen_days from public.it_settings where company_id = t.company_id), 7);
  if coalesce(t.resolved_at, t.created_at) < now() - make_interval(days => days) then raise exception 'مضت مدة إعادة الفتح، ارفع طلبا جديدا'; end if;
  insert into public.it_ticket_notes(ticket_id, company_id, by_user, by_name, body) values (p_id, t.company_id, (select auth.uid()), public.signer_name(t.company_id), 'أعاد فتح الطلب: ' || left(btrim(p_reason), 1900));
  update public.it_tickets set status = 'open' where id = p_id;
end $$;

-- the person on call acknowledges a page
create or replace function public.it_page_ack(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  update public.it_pages set acked_at = now() where id = p_id and user_id = (select auth.uid()) and acked_at is null;
  if not found then raise exception 'غير موجود' using errcode = '42501'; end if;
end $$;
create or replace function public.it_esc_seen(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.it_escalations set seen_at = now() where company_id = p_company and to_user = (select auth.uid()) and seen_at is null;
end $$;

-- escalation: 75 % of the time gone → the group lead (else the company's chosen supervisor, else the owner); past the target → again
create or replace function public.it_escalate_co(p_company uuid) returns int language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; pct numeric; lvl int; st public.it_settings;
begin
  select * into st from public.it_settings where company_id = p_company;
  pct := coalesce(st.esc_pct, 75) / 100.0;
  for r in select t.id, t.group_id, t.due_at, t.esc_level from public.it_tickets t
            where t.company_id = p_company and t.status in ('open','in_progress') and t.esc_level < 2 and now() >= t.created_at + (t.due_at - t.created_at) * pct loop
    lvl := case when now() > r.due_at then 2 else 1 end;
    if lvl > r.esc_level then
      update public.it_tickets set esc_level = lvl where id = r.id;
      insert into public.it_escalations(company_id, ticket_id, level, to_user)
      values (p_company, r.id, lvl, coalesce((select g.lead_user from public.it_groups g where g.id = r.group_id), st.esc_user, public.it_owner(p_company)));
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

/* ===================== 2. knowledge base ===================== */
create table if not exists public.it_kb (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  body text not null check (length(btrim(body)) between 3 and 20000),
  category text check (length(category) <= 60),
  tags text[] not null default '{}',
  audience text not null default 'all' check (audience in ('all','team')),
  status text not null default 'draft' check (status in ('draft','published','retired')),
  problem_id uuid references public.it_problems(id) on delete set null,
  ticket_id uuid references public.it_tickets(id) on delete set null,
  views int not null default 0, helpful int not null default 0, unhelpful int not null default 0, solved int not null default 0,
  author_name text, review_on date,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(), published_at timestamptz,
  unique (company_id, no)
);
create index if not exists it_kb_co on public.it_kb(company_id, status);
create index if not exists it_kb_problem on public.it_kb(problem_id);
create index if not exists it_kb_ticket on public.it_kb(ticket_id);
create table if not exists public.it_kb_hits (
  kb_id uuid not null references public.it_kb(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('helpful','unhelpful','solved')),
  at timestamptz not null default now(),
  primary key (kb_id, user_id, kind)
);
create index if not exists it_kb_hits_co on public.it_kb_hits(company_id, at);
create index if not exists it_kb_hits_u on public.it_kb_hits(user_id);
create or replace function public.it_kb_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.no := public.next_doc_no(new.company_id, 'KB'); new.author_name := coalesce(new.author_name, public.signer_name(new.company_id)); new.created_by := (select auth.uid());
    new.views := 0; new.helpful := 0; new.unhelpful := 0; new.solved := 0;
  else
    new.no := old.no; new.company_id := old.company_id; new.created_by := old.created_by;
    if coalesce(current_setting('waad.it_kb', true), '') <> '1' then new.views := old.views; new.helpful := old.helpful; new.unhelpful := old.unhelpful; new.solved := old.solved; end if;
  end if;
  if new.problem_id is not null and not exists(select 1 from public.it_problems p where p.id = new.problem_id and p.company_id = new.company_id) then raise exception 'المشكلة ليست في منشأتك'; end if;
  if new.ticket_id is not null and not exists(select 1 from public.it_tickets p where p.id = new.ticket_id and p.company_id = new.company_id) then raise exception 'الطلب ليس في منشأتك'; end if;
  new.updated_at := now();
  if new.status = 'published' and (tg_op = 'INSERT' or old.status <> 'published') then new.published_at := now(); end if;
  return new;
end $$;
drop trigger if exists it_kb_trg on public.it_kb;
create trigger it_kb_trg before insert or update on public.it_kb for each row execute function public.it_kb_trg();

-- self-service search before a ticket: published articles for everyone, every article for the IT team; best matches first
create or replace function public.it_kb_search(p_company uuid, p_q text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare w text[]; team boolean;
begin
  if not public.is_member(p_company) or not public.tier_ok(p_company, 'numow') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  team := p_company in (select public.it_cos());
  w := array(select distinct lower(x) from regexp_split_to_table(left(coalesce(p_q, ''), 300), '[\s،,.؟?!:;()\-/]+') x where length(x) >= 3 limit 12);
  return coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'no', k.no, 'title', k.title, 'category', k.category, 'snippet', left(k.body, 240), 'score', k.sc) order by k.sc desc, k.solved desc)
    from (select k.*, (select count(*) from unnest(w) x where lower(k.title) like '%' || x || '%') * 3
                     + (select count(*) from unnest(w) x where lower(k.body) like '%' || x || '%' or lower(array_to_string(k.tags, ' ')) like '%' || x || '%') sc
            from public.it_kb k where k.company_id = p_company and (team or (k.status = 'published' and k.audience = 'all'))) k
   where (cardinality(w) = 0 and k.status = 'published') or k.sc > 0 limit case when cardinality(w) = 0 then 20 else 8 end), '[]');
end $$;
-- one article (counts a view)
create or replace function public.it_kb_open(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare k public.it_kb;
begin
  select * into k from public.it_kb where id = p_id;
  if not found or not public.is_member(k.company_id) or not (k.company_id in (select public.it_cos()) or (k.status = 'published' and k.audience = 'all')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform set_config('waad.it_kb', '1', true);
  update public.it_kb set views = views + 1 where id = p_id;
  perform set_config('waad.it_kb', '', true);
  return jsonb_build_object('id', k.id, 'no', k.no, 'title', k.title, 'body', k.body, 'category', k.category, 'tags', k.tags, 'updated_at', k.updated_at, 'author', k.author_name);
end $$;
-- «helpful» / «not helpful» / «this solved my problem» (once per person and kind; «solved» = a ticket not needed)
create or replace function public.it_kb_feedback(p_id uuid, p_kind text) returns void language plpgsql security definer set search_path = public as $$
declare k public.it_kb;
begin
  select * into k from public.it_kb where id = p_id;
  if not found or not public.is_member(k.company_id) or k.status <> 'published' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind not in ('helpful','unhelpful','solved') then raise exception 'نوع غير معروف'; end if;
  insert into public.it_kb_hits(kb_id, user_id, company_id, kind) values (p_id, (select auth.uid()), k.company_id, p_kind) on conflict do nothing;
  if not found then return; end if;
  perform set_config('waad.it_kb', '1', true);
  update public.it_kb set helpful = helpful + (p_kind = 'helpful')::int, unhelpful = unhelpful + (p_kind = 'unhelpful')::int, solved = solved + (p_kind = 'solved')::int where id = p_id;
  perform set_config('waad.it_kb', '', true);
end $$;
-- a draft article from a solved ticket or from a problem's known error (root cause + workaround)
create or replace function public.it_kb_from(p_ticket uuid, p_problem uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare t public.it_tickets; p public.it_problems; id uuid;
begin
  if p_ticket is not null then
    select * into t from public.it_tickets where it_tickets.id = p_ticket;
    if not found then raise exception 'غير موجود'; end if;
    perform public.it_need(t.company_id);
    if length(btrim(coalesce(t.resolution, ''))) < 3 then raise exception 'اكتب حل الطلب أولا'; end if;
    insert into public.it_kb(company_id, title, body, category, ticket_id, problem_id)
    values (t.company_id, left(t.subject, 200), left('المشكلة: ' || coalesce(t.body, t.subject) || E'\n\nالحل: ' || t.resolution, 20000), t.category, t.id, t.problem_id) returning it_kb.id into id;
  else
    select * into p from public.it_problems where it_problems.id = p_problem;
    if not found then raise exception 'غير موجود'; end if;
    perform public.it_need(p.company_id);
    if length(btrim(coalesce(p.workaround, '') || coalesce(p.root_cause, ''))) < 3 then raise exception 'اكتب السبب الجذري أو الحل المؤقت أولا'; end if;
    insert into public.it_kb(company_id, title, body, problem_id)
    values (p.company_id, left(p.title, 200), left(coalesce(p.description || E'\n\n', '') || coalesce('السبب: ' || p.root_cause || E'\n\n', '') || coalesce('الحل المؤقت: ' || p.workaround, ''), 20000), p.id)
    returning it_kb.id into id;
  end if;
  return id;
end $$;

/* ===================== 3. attachments (screenshots, logs, signed forms, wipe certificates, evidence) ===================== */
create table if not exists public.it_files (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  ref_id uuid not null,
  ref_kind text,
  file_name text not null check (length(file_name) between 1 and 200),
  mime text not null check (mime in ('application/pdf','image/jpeg','image/png','image/webp','image/gif','text/plain','text/csv','application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')),
  size int not null default 0,
  data text check (data is null or length(data) <= 7500000),
  path text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists it_files_ref on public.it_files(ref_id, created_at);
create index if not exists it_files_co on public.it_files(company_id);
create unique index if not exists it_files_path on public.it_files(path) where path is not null;
create index if not exists it_files_to_move on public.it_files(id) where data is not null;
create index if not exists it_files_by on public.it_files(created_by);
-- the parent decides the company and who may attach: a ticket (its requester or the IT team), any other IT record (the IT team only)
create or replace function public.it_files_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare c uuid; k text; t public.it_tickets;
begin
  select * into t from public.it_tickets where id = new.ref_id;
  if found then
    if not (t.company_id in (select public.it_cos()) or (t.requester = (select auth.uid()) and t.status not in ('closed','rejected'))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    c := t.company_id; k := 'ticket';
  else
    select x.company_id, x.k into c, k from (
      select company_id, 'asset' k from public.it_assets where id = new.ref_id union all
      select company_id, 'control' from public.it_controls where id = new.ref_id union all
      select company_id, 'security' from public.it_sec_incidents where id = new.ref_id union all
      select company_id, 'kb' from public.it_kb where id = new.ref_id union all
      select company_id, 'backup' from public.it_backups where id = new.ref_id union all
      select company_id, 'vuln' from public.it_vulns where id = new.ref_id union all
      select company_id, 'change' from public.it_changes where id = new.ref_id union all
      select company_id, 'major' from public.it_majors where id = new.ref_id union all
      select company_id, 'cert' from public.it_certs where id = new.ref_id union all
      select company_id, 'vendor' from public.it_vendors where id = new.ref_id union all
      select company_id, 'problem' from public.it_problems where id = new.ref_id) x limit 1;
    if c is null or c not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  end if;
  if (select count(*) from public.it_files f where f.ref_id = new.ref_id) >= 30 then raise exception 'وصلت إلى حد المرفقات لهذا السجل'; end if;
  new.company_id := c; new.ref_kind := k; new.created_by := (select auth.uid()); new.created_at := now();
  return new;
end $$;
drop trigger if exists aa_it_files_guard on public.it_files;
create trigger aa_it_files_guard before insert on public.it_files for each row execute function public.it_files_guard();
drop trigger if exists aa_file_size on public.it_files;
create trigger aa_file_size before insert or update of data, size, path on public.it_files for each row execute function public.file_size_guard();
drop trigger if exists files_quota on public.it_files;
create trigger files_quota before insert or update of data on public.it_files for each row execute function public.files_quota_guard();
drop trigger if exists file_trash on public.it_files;
create trigger file_trash after delete on public.it_files for each row when (old.path is not null) execute function public.file_trash_add();
drop trigger if exists zz_file_path_guard on public.it_files;
create trigger zz_file_path_guard before insert or update of path on public.it_files for each row execute function public.file_path_guard();
-- the file store knows the new table (0288's lists + it_files)
create or replace function public.file_tables() returns text[] language sql immutable as $$
  select array['agreement_files','archive_docs','candidate_files','company_document_files','contract_files','custody_files','document_files',
               'project_docs','purchase_bill_files','request_attachments','supplier_inbox_files','travel_files','vehicle_files','mail_applications','gov_docs','law_firm_files',
               'supplier_files','it_files']
$$;
create or replace function public.company_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(size), 0)::bigint from (select company_id, size from public.request_attachments union all select company_id, size from public.travel_files union all select company_id, size from public.candidate_files union all select company_id, size from public.contract_files union all select company_id, size from public.document_files union all select company_id, size from public.custody_files union all select company_id, size from public.company_document_files union all select company_id, size from public.vehicle_files union all select company_id, size from public.purchase_bill_files union all select company_id, size from public.supplier_inbox_files union all select company_id, size from public.agreement_files union all select company_id, size from public.archive_docs union all select company_id, size from public.project_docs
    union all select company_id, size from public.gov_docs
    union all select company_id, size from public.law_firm_files
    union all select company_id, size from public.supplier_files
    union all select company_id, size from public.it_files   -- IT ticket and register attachments (0289)
    -- GRC audit evidence (0287) is kept inline as base64 (max 5 MB): count its decoded size
    union all select company_id, length(data)::bigint * 3 / 4 from public.audit_evidence where data is not null
    union all select company_id, size from public.mail_applications where data is not null or path is not null) f where f.company_id = p_company
$$;


/* ===================== 4. e-mail to ticket (the customer-service mail job reads this mailbox too) ===================== */
create table if not exists public.it_mailboxes (
  company_id uuid primary key references public.companies(id) on delete cascade,
  email text not null check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200),
  host text not null check (host ~ '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$' and length(host) <= 120),
  port int not null default 993 check (port = 993),
  username text not null check (length(username) between 3 and 200),
  only_staff boolean not null default true,
  enabled boolean not null default true,
  since date not null default current_date,
  last_check_at timestamptz, last_status text check (last_status in ('ok', 'auth', 'connect', 'error')),
  last_count int not null default 0, total int not null default 0,
  updated_by uuid default auth.uid(), updated_at timestamptz not null default now()
);
create table if not exists public.it_mailbox_secrets (company_id uuid primary key references public.companies(id) on delete cascade, secret text not null check (length(secret) between 4 and 200));
create table if not exists public.it_mail_seen (company_id uuid not null references public.companies(id) on delete cascade, k text not null check (length(k) <= 400), at timestamptz not null default now(), primary key (company_id, k));
alter table public.it_mailboxes enable row level security;
alter table public.it_mailbox_secrets enable row level security;
alter table public.it_mail_seen enable row level security;
create policy it_mailboxes_read on public.it_mailboxes for select to authenticated using (company_id in (select public.it_cos()));
revoke all on public.it_mailboxes from anon;
revoke insert, update, delete on public.it_mailboxes from authenticated;
grant select on public.it_mailboxes to authenticated;
revoke all on public.it_mailbox_secrets, public.it_mail_seen from public, anon, authenticated;

create or replace function public.it_mailbox_set(p_company uuid, p_email text, p_host text, p_username text, p_password text, p_only_staff boolean default true) returns void
language plpgsql security definer set search_path = public as $$
declare had boolean;
begin
  perform public.it_need(p_company);
  if p_email is null or btrim(p_email) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if lower(btrim(coalesce(p_host, ''))) ~ '(outlook|office365|hotmail|live)\.com$' then raise exception 'بريد مايكروسوفت لا يقبل كلمات مرور التطبيقات للقراءة، ولا يمكن ربطه بهذه الطريقة'; end if;
  had := exists(select 1 from public.it_mailbox_secrets where company_id = p_company);
  if not had and length(coalesce(p_password, '')) < 4 then raise exception 'أدخل كلمة مرور التطبيق'; end if;
  if had and length(coalesce(p_password, '')) < 4 and exists(select 1 from public.it_mailboxes m where m.company_id = p_company and (m.host is distinct from lower(btrim(p_host))
       or m.username is distinct from btrim(coalesce(nullif(btrim(p_username), ''), p_email)) or m.email is distinct from lower(btrim(p_email)))) then
    raise exception 'أدخل كلمة مرور التطبيق من جديد عند تغيير البريد أو الخادم أو اسم المستخدم'; end if;
  insert into public.it_mailboxes(company_id, email, host, username, only_staff, enabled, since, last_status, last_check_at, updated_by, updated_at)
  values (p_company, lower(btrim(p_email)), lower(btrim(p_host)), btrim(coalesce(nullif(btrim(p_username), ''), p_email)), coalesce(p_only_staff, true), true, public.riyadh_today() - 2, null, null, (select auth.uid()), now())
  on conflict (company_id) do update set email = excluded.email, host = excluded.host, username = excluded.username, only_staff = excluded.only_staff, enabled = true,
     last_status = null, last_check_at = null, updated_by = excluded.updated_by, updated_at = now();
  if length(coalesce(p_password, '')) >= 4 then
    insert into public.it_mailbox_secrets(company_id, secret) values (p_company, regexp_replace(p_password, '\s', '', 'g')) on conflict (company_id) do update set secret = excluded.secret;
  end if;
end $$;
create or replace function public.it_mailbox_off(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  update public.it_mailboxes set enabled = false, updated_by = (select auth.uid()), updated_at = now() where company_id = p_company;
  delete from public.it_mailbox_secrets where company_id = p_company;
end $$;
-- for the job only (support_mail.py)
create or replace function public.it_mailboxes_due() returns table(company_id uuid, email text, host text, port int, username text, secret text, since date)
language sql stable security definer set search_path = public as $$
  select m.company_id, m.email, m.host, m.port, m.username, s.secret, greatest(m.since, public.riyadh_today() - 7)
    from public.it_mailboxes m join public.it_mailbox_secrets s on s.company_id = m.company_id
   where m.enabled and public.tier_ok(m.company_id, 'numow')
$$;
create or replace function public.it_mailbox_result(p_company uuid, p_status text, p_count int) returns void language sql security definer set search_path = public as $$
  update public.it_mailboxes set last_check_at = now(), last_status = p_status, last_count = coalesce(p_count, 0), total = total + coalesce(p_count, 0) where company_id = p_company;
  delete from public.it_mail_seen where company_id = p_company and at < now() - interval '90 days';
$$;
create or replace function public.it_mail_skip(p_company uuid, p_key text) returns void language sql security definer set search_path = public as $$
  insert into public.it_mail_seen(company_id, k) values (p_company, left(p_key, 400)) on conflict do nothing;
$$;
-- one message: a reply naming «IT-0001» from that ticket's requester → his note on it; otherwise a new ticket from the staff member
-- with that e-mail (login or employee file). Unknown senders are skipped unless the company allows them (only_staff = false).
create or replace function public.it_mail_add(p_company uuid, p_key text, p_from_name text, p_from_email text, p_subject text, p_body text) returns text
language plpgsql security definer set search_path = public as $$
declare tk public.it_tickets; tno text := (regexp_match(coalesce(p_subject, ''), '(IT-\d{4,})', 'i'))[1]; em text := lower(btrim(coalesce(p_from_email, '')));
  body text := left(btrim(coalesce(nullif(btrim(p_body), ''), p_subject, '')), 4000); u uuid; emp uuid; mb public.it_mailboxes; pr text;
begin
  if exists(select 1 from public.it_mail_seen where company_id = p_company and k = left(p_key, 400)) then return 'seen'; end if;
  insert into public.it_mail_seen(company_id, k) values (p_company, left(p_key, 400));
  select * into mb from public.it_mailboxes where company_id = p_company;
  if not found or not mb.enabled then return 'seen'; end if;
  if (select count(*) from public.it_tickets where company_id = p_company and source = 'email' and created_at > now() - interval '1 day') >= 300 then return 'seen'; end if;
  -- the staff member with this address
  select m.user_id, m.employee_id into u, emp from public.members m join auth.users au on au.id = m.user_id left join public.employees e on e.id = m.employee_id
   where m.company_id = p_company and em <> '' and (lower(au.email) = em or lower(e.email) = em) order by (lower(au.email) = em) desc limit 1;
  if tno is not null then
    select * into tk from public.it_tickets where company_id = p_company and upper(no) = upper(tno);
    if found and em <> '' and (tk.from_email = em or (u is not null and tk.requester = u))
       and (select count(*) from public.it_ticket_notes n where n.ticket_id = tk.id and n.at > now() - interval '1 day') < 50 then
      insert into public.it_ticket_notes(ticket_id, company_id, by_user, by_name, body) values (tk.id, p_company, tk.requester, coalesce(nullif(btrim(p_from_name), ''), em), coalesce(nullif(left(body, 2000), ''), '…'));
      if tk.status in ('waiting','resolved') then update public.it_tickets set status = 'open' where id = tk.id; end if;
      return 'note';
    end if;
  end if;
  if u is null and mb.only_staff then return 'seen'; end if;
  pr := public.it_priority(public.it_matrix(p_company), 'low', 'medium');
  insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, impact, urgency, priority, subject, body, source, from_email, due_at, response_due_at)
  values (p_company, public.next_doc_no(p_company, 'IT'), coalesce(u, public.it_owner(p_company)),
          left(coalesce(case when u is not null then public.it_user_name(p_company, u) end, nullif(btrim(coalesce(p_from_name, '') || ' <' || em || '>'), '<>')), 200),
          emp, 'other', 'low', 'medium', pr, left(coalesce(nullif(btrim(p_subject), ''), '(بدون عنوان)'), 200), nullif(body, ''), 'email', nullif(em, ''),
          now() + make_interval(secs => public.it_target_h(p_company, 'res', pr) * 3600), public.it_add_work(p_company, now(), public.it_target_h(p_company, 'resp', pr)));
  return 'new';
end $$;

/* ===================== 5. catalog: forms, approval chains, access granted on completion ===================== */
alter table public.it_catalog add column if not exists fields jsonb not null default '[]';
alter table public.it_catalog add column if not exists chain text[] not null default '{}';
alter table public.it_catalog add column if not exists system_id uuid;
alter table public.it_catalog add column if not exists level text;
alter table public.it_catalog add column if not exists access_days int;
alter table public.it_catalog drop constraint if exists it_catalog_more_check;
alter table public.it_catalog add constraint it_catalog_more_check check (jsonb_typeof(fields) = 'array' and length(fields::text) <= 8000 and cardinality(chain) <= 5
  and chain <@ array['manager','owner','admin','hr','finance','system_owner'] and (access_days is null or access_days between 1 and 365) and (level is null or length(level) <= 80));

-- who approves one step for a requester
create or replace function public.it_step_user(p_company uuid, p_kind text, p_emp uuid, p_system uuid, p_me uuid) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare u uuid;
begin
  if p_kind = 'manager' then
    u := public.it_emp_user(p_company, (select e.manager_id from public.employees e where e.id = p_emp));
  elsif p_kind = 'system_owner' then
    u := public.it_emp_user(p_company, (select s.owner_emp from public.it_systems s where s.id = p_system));
  elsif p_kind in ('owner','admin','hr','finance') then
    select user_id into u from public.members where company_id = p_company and (role = p_kind or p_kind = any(coalesce(extra_roles, '{}'))) and user_id is distinct from p_me order by created_at limit 1;
  end if;
  return coalesce(u, public.it_owner(p_company));
end $$;

drop function if exists public.it_catalog_order(uuid, text);
create or replace function public.it_catalog_order(p_item uuid, p_body text default null, p_form jsonb default '{}') returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.it_catalog; me uuid := (select auth.uid()); emp uuid; appr uuid; tid uuid; t text; i int := 0; f jsonb; v text; ans jsonb := '{}'; ch text[];
begin
  select * into c from public.it_catalog where id = p_item and active;
  if not found or not public.is_member(c.company_id) then raise exception 'غير متاح'; end if;
  select employee_id into emp from public.members where company_id = c.company_id and user_id = me;
  -- the request form: required fields, types, choices
  for f in select * from jsonb_array_elements(c.fields) loop
    v := btrim(coalesce(p_form ->> (f->>'key'), ''));
    if v = '' then
      if coalesce((f->>'required')::boolean, false) then raise exception 'أكمل الحقل: %', f->>'label'; end if;
      continue;
    end if;
    if f->>'type' = 'number' and v !~ '^-?\d+(\.\d+)?$' then raise exception 'الحقل «%» رقم', f->>'label'; end if;
    if f->>'type' = 'date' and v !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'الحقل «%» تاريخ', f->>'label'; end if;
    if f->>'type' = 'select' and not (f->'options') ? v then raise exception 'اختر من قائمة «%»', f->>'label'; end if;
    ans := ans || jsonb_build_object(f->>'key', left(v, 500));
  end loop;
  if c.system_id is not null and ans ? 'days' and ((ans->>'days') !~ '^\d{1,3}$' or (ans->>'days')::int not between 1 and 365) then raise exception 'مدة الصلاحية من 1 إلى 365 يوما'; end if;
  ch := case when cardinality(c.chain) > 0 then c.chain when c.approver = 'none' then '{}'::text[] else array[c.approver] end;
  if cardinality(ch) > 0 then appr := public.it_step_user(c.company_id, ch[1], emp, c.system_id, me); end if;
  insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, impact, urgency, priority, subject, body, due_at, catalog_id, status,
                                approver_user, approver_name, form, approval_chain, approval_step, source)
  values (c.company_id, public.next_doc_no(c.company_id, 'IT'), me, public.signer_name(c.company_id), emp, c.category, 'low', 'medium', 'normal', c.name, nullif(btrim(coalesce(p_body, '')), ''),
          now() + make_interval(days => c.days), c.id, case when appr is null then 'open' else 'pending_approval' end, appr, public.it_user_name(c.company_id, appr),
          case when ans = '{}' then null else ans end, case when cardinality(ch) > 0 then ch end, case when cardinality(ch) > 0 then 1 end, 'catalog')
  returning id into tid;
  update public.it_tickets set response_due_at = public.it_add_work(company_id, now(), public.it_target_h(company_id, 'resp', 'normal')) where id = tid and status = 'open';
  foreach t in array c.tasks loop i := i + 1; insert into public.it_ticket_tasks(ticket_id, company_id, title, sort) values (tid, c.company_id, left(t, 200), i); end loop;
  return tid;
end $$;

-- an approval step: the next approver in the chain, or open for IT after the last one
create or replace function public.it_request_decide(p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare t public.it_tickets; nxt uuid; sys uuid;
begin
  select * into t from public.it_tickets where id = p_id for update;
  if not found or t.status <> 'pending_approval' then raise exception 'الطلب ليس بانتظار الاعتماد'; end if;
  if not (t.approver_user = (select auth.uid()) or public.has_role(t.company_id, array['owner'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.requester = (select auth.uid()) and not public.has_role(t.company_id, array['owner']) then raise exception 'لا تعتمد طلبك بنفسك'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  insert into public.it_ticket_notes(ticket_id, company_id, by_user, by_name, body)
  values (p_id, t.company_id, (select auth.uid()), public.signer_name(t.company_id), case when p_ok then 'اعتمد الطلب' else 'رفض الطلب' end
          || case when t.approval_chain is not null then ' (' || coalesce(t.approval_step, 1) || '/' || cardinality(t.approval_chain) || ')' else '' end || coalesce(': ' || nullif(btrim(p_note), ''), ''));
  if p_ok and t.approval_chain is not null and coalesce(t.approval_step, 1) < cardinality(t.approval_chain) then
    select system_id into sys from public.it_catalog where id = t.catalog_id;
    nxt := public.it_step_user(t.company_id, t.approval_chain[t.approval_step + 1], t.employee_id, sys, t.requester);
    update public.it_tickets set approval_step = approval_step + 1, approver_user = nxt, approver_name = public.it_user_name(t.company_id, nxt) where id = p_id;
    return;
  end if;
  update public.it_tickets set status = case when p_ok then 'open' else 'rejected' end, decided_at = now(),
         resolution = case when p_ok then resolution else btrim(p_note) end,
         due_at = case when p_ok then now() + (due_at - created_at) else due_at end where id = p_id;
end $$;

/* ===================== 6. CMDB: configuration items and their dependencies ===================== */
create table if not exists public.it_cis (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  kind text not null default 'application' check (kind in ('service','application','server','vm','database','network','storage','cloud','endpoint','other')),
  asset_id uuid references public.it_assets(id) on delete set null,
  owner_emp uuid references public.employees(id) on delete set null,
  criticality text not null default 'medium' check (criticality in ('low','medium','high','critical')),
  environment text not null default 'prod' check (environment in ('prod','test','dev')),
  status text not null default 'active' check (status in ('active','retired')),
  show_on_status boolean not null default false,
  svc_status text not null default 'operational' check (svc_status in ('operational','degraded','outage','maintenance')),
  description text check (length(description) <= 1000),
  location text check (length(location) <= 120),
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create index if not exists it_cis_co on public.it_cis(company_id);
create index if not exists it_cis_asset on public.it_cis(asset_id);
create index if not exists it_cis_owner on public.it_cis(owner_emp);
-- «A needs B»: if B stops, A is affected
create table if not exists public.it_ci_rels (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  from_ci uuid not null references public.it_cis(id) on delete cascade,
  to_ci uuid not null references public.it_cis(id) on delete cascade,
  kind text not null default 'depends_on' check (kind in ('depends_on','runs_on','installed_on','uses','backed_up_by')),
  unique (from_ci, to_ci, kind), check (from_ci <> to_ci)
);
create index if not exists it_ci_rels_co on public.it_ci_rels(company_id);
create index if not exists it_ci_rels_to on public.it_ci_rels(to_ci);
create or replace function public.it_ci_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'it_ci_rels' then
    if (select count(*) from public.it_cis c where c.id in (new.from_ci, new.to_ci) and c.company_id = new.company_id) <> 2 then raise exception 'العنصر ليس في منشأتك'; end if;
  elsif new.asset_id is not null and not exists(select 1 from public.it_assets a where a.id = new.asset_id and a.company_id = new.company_id) then raise exception 'الجهاز ليس في منشأتك';
  elsif new.owner_emp is not null and not exists(select 1 from public.employees e where e.id = new.owner_emp and e.company_id = new.company_id) then raise exception 'الموظف ليس في منشأتك';
  end if;
  return new;
end $$;
drop trigger if exists it_ci_guard on public.it_cis;
create trigger it_ci_guard before insert or update on public.it_cis for each row execute function public.it_ci_guard();
drop trigger if exists it_ci_guard on public.it_ci_rels;
create trigger it_ci_guard before insert or update on public.it_ci_rels for each row execute function public.it_ci_guard();
-- what stops when this item stops (every item that needs it, directly or through others; 10 levels)
create or replace function public.it_ci_impact(p_ci uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.it_cis where id = p_ci;
  perform public.it_need(c);
  return coalesce((with recursive up(id, depth) as (
      select p_ci, 0
      union
      select r.from_ci, u.depth + 1 from public.it_ci_rels r join up u on r.to_ci = u.id where u.depth < 10)
    select jsonb_agg(jsonb_build_object('id', x.id, 'name', ci.name, 'kind', ci.kind, 'criticality', ci.criticality, 'depth', x.d) order by x.d, ci.name)
      from (select id, min(depth) d from up where id <> p_ci group by id) x join public.it_cis ci on ci.id = x.id), '[]');
end $$;

/* ===================== 7. major incidents and the status page ===================== */
create table if not exists public.it_majors (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  ci_id uuid references public.it_cis(id) on delete set null,
  severity text not null default 'sev2' check (severity in ('sev1','sev2','sev3')),
  status text not null default 'investigating' check (status in ('investigating','identified','monitoring','resolved','closed')),
  lead_user uuid references auth.users(id) on delete set null, lead_name text,
  notice text check (length(notice) <= 1000),
  notify_all boolean not null default true,
  started_at timestamptz not null default now(), resolved_at timestamptz, closed_at timestamptz,
  root_cause text check (length(root_cause) <= 4000), postmortem text check (length(postmortem) <= 8000), actions text check (length(actions) <= 4000),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists it_majors_co on public.it_majors(company_id, status);
create index if not exists it_majors_ci on public.it_majors(ci_id);
create index if not exists it_majors_lead on public.it_majors(lead_user);
create table if not exists public.it_major_updates (
  id uuid primary key default gen_random_uuid(),
  major_id uuid not null references public.it_majors(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  status text not null, body text not null check (length(btrim(body)) between 2 and 1000),
  by_name text, at timestamptz not null default now()
);
create index if not exists it_major_updates_m on public.it_major_updates(major_id, at);
create index if not exists it_major_updates_co on public.it_major_updates(company_id);

create or replace function public.it_major_declare(p_company uuid, p_title text, p_ci uuid, p_severity text, p_notice text, p_tickets uuid[] default '{}') returns uuid
language plpgsql security definer set search_path = public as $$
declare mid uuid;
begin
  perform public.it_need(p_company);
  if p_ci is not null and not exists(select 1 from public.it_cis c where c.id = p_ci and c.company_id = p_company) then raise exception 'الخدمة ليست في منشأتك'; end if;
  if coalesce(p_severity, '') not in ('sev1','sev2','sev3') then raise exception 'اختر درجة الحادث'; end if;
  if length(btrim(coalesce(p_notice, ''))) < 5 then raise exception 'اكتب رسالة للموظفين عن العطل'; end if;
  insert into public.it_majors(company_id, no, title, ci_id, severity, lead_user, lead_name, notice)
  values (p_company, public.next_doc_no(p_company, 'MI'), btrim(p_title), p_ci, p_severity, (select auth.uid()), public.signer_name(p_company), btrim(p_notice)) returning it_majors.id into mid;
  insert into public.it_major_updates(major_id, company_id, status, body, by_name) values (mid, p_company, 'investigating', btrim(p_notice), public.signer_name(p_company));
  update public.it_tickets set major_id = mid where company_id = p_company and id = any(coalesce(p_tickets, '{}')) and status not in ('resolved','closed','rejected');
  if p_ci is not null then update public.it_cis set svc_status = case when p_severity = 'sev3' then 'degraded' else 'outage' end where id = p_ci; end if;
  return mid;
end $$;
-- a new update to everyone; resolving closes the linked tickets with the same answer; closing needs the review written
create or replace function public.it_major_update(p_id uuid, p_status text, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare m public.it_majors;
begin
  select * into m from public.it_majors where id = p_id for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(m.company_id);
  if m.status = 'closed' then raise exception 'الحادث مغلق'; end if;
  if coalesce(p_status, '') not in ('investigating','identified','monitoring','resolved','closed') then raise exception 'حالة غير معروفة'; end if;
  if length(btrim(coalesce(p_body, ''))) < 2 then raise exception 'اكتب التحديث'; end if;
  if p_status = 'closed' and (length(btrim(coalesce(m.root_cause, ''))) < 3 or length(btrim(coalesce(m.postmortem, ''))) < 3) then raise exception 'اكتب السبب الجذري ومراجعة ما بعد الحادث قبل الإغلاق'; end if;
  insert into public.it_major_updates(major_id, company_id, status, body, by_name) values (p_id, m.company_id, p_status, left(btrim(p_body), 1000), public.signer_name(m.company_id));
  update public.it_majors set status = p_status, notice = left(btrim(p_body), 1000),
         resolved_at = case when p_status in ('resolved','closed') then coalesce(resolved_at, now()) else null end,
         closed_at = case when p_status = 'closed' then now() end where id = p_id;
  if p_status in ('resolved','closed') then
    update public.it_tickets set status = 'resolved', resolved_at = coalesce(resolved_at, now()), resolution = coalesce(resolution, 'حُلّ ضمن الحادث ' || m.no || ': ' || left(btrim(p_body), 1500))
     where major_id = p_id and status not in ('resolved','closed','rejected');
    if m.ci_id is not null and not exists(select 1 from public.it_majors x where x.ci_id = m.ci_id and x.id <> p_id and x.status not in ('resolved','closed')) then
      update public.it_cis set svc_status = 'operational' where id = m.ci_id; end if;
  end if;
end $$;
create or replace function public.it_major_review(p_id uuid, p_root text, p_review text, p_actions text) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.it_majors where id = p_id;
  perform public.it_need(c);
  update public.it_majors set root_cause = nullif(left(btrim(coalesce(p_root, '')), 4000), ''), postmortem = nullif(left(btrim(coalesce(p_review, '')), 8000), ''),
         actions = nullif(left(btrim(coalesce(p_actions, '')), 4000), '') where id = p_id;
end $$;
create or replace function public.it_major_link(p_ticket uuid, p_major uuid) returns void language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.it_tickets where id = p_ticket;
  perform public.it_need(c);
  if p_major is not null and not exists(select 1 from public.it_majors m where m.id = p_major and m.company_id = c) then raise exception 'الحادث ليس في منشأتك'; end if;
  update public.it_tickets set major_id = p_major where id = p_ticket;
end $$;
-- «I am affected too»: the employee's own ticket under the incident (one per person)
create or replace function public.it_major_affected(p_id uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare m public.it_majors; tid uuid; pr text;
begin
  select * into m from public.it_majors where id = p_id;
  if not found or not public.is_member(m.company_id) or m.status in ('resolved','closed') then raise exception 'غير متاح' using errcode = '42501'; end if;
  select id into tid from public.it_tickets where major_id = p_id and requester = (select auth.uid());
  if found then return tid; end if;
  pr := public.it_priority(public.it_matrix(m.company_id), 'high', 'medium');
  insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, impact, urgency, priority, subject, ci_id, major_id, source, due_at, response_due_at)
  values (m.company_id, public.next_doc_no(m.company_id, 'IT'), (select auth.uid()), public.signer_name(m.company_id), public.my_employee(m.company_id), 'other', 'high', 'medium', pr,
          left('متأثر بالعطل: ' || m.title, 200), m.ci_id, p_id, 'major', now() + make_interval(secs => public.it_target_h(m.company_id, 'res', pr) * 3600), now() + interval '1 hour')
  returning id into tid;
  return tid;
end $$;
-- the status page every employee sees: services shown on it and the incidents now (and those resolved in the last day)
create or replace function public.it_status(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) or not public.tier_ok(p_company, 'numow') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'services', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'status', c.svc_status) order by c.name) from public.it_cis c
                          where c.company_id = p_company and c.show_on_status and c.status = 'active'), '[]'),
    'incidents', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'title', m.title, 'status', m.status, 'severity', m.severity, 'notice', m.notice,
                          'started_at', m.started_at, 'resolved_at', m.resolved_at, 'service', (select name from public.it_cis where id = m.ci_id),
                          'mine', exists(select 1 from public.it_tickets t where t.major_id = m.id and t.requester = (select auth.uid())),
                          'updates', (select coalesce(jsonb_agg(jsonb_build_object('status', u.status, 'body', u.body, 'at', u.at) order by u.at desc), '[]')
                                        from (select * from public.it_major_updates u where u.major_id = m.id order by u.at desc limit 5) u)) order by m.started_at desc)
                          from public.it_majors m where m.company_id = p_company and m.notify_all and (m.status not in ('resolved','closed') or m.resolved_at > now() - interval '1 day')), '[]'));
end $$;

/* ===================== 8. change management: CAB, freezes, affected items, conflicts, review after ===================== */
create table if not exists public.it_freezes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 120),
  starts_at timestamptz not null, ends_at timestamptz not null, note text check (length(note) <= 500),
  created_at timestamptz not null default now(), check (ends_at > starts_at)
);
create index if not exists it_freezes_co on public.it_freezes(company_id, starts_at);
create table if not exists public.it_change_cis (
  change_id uuid not null references public.it_changes(id) on delete cascade,
  ci_id uuid not null references public.it_cis(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  primary key (change_id, ci_id)
);
create index if not exists it_change_cis_ci on public.it_change_cis(ci_id);
create index if not exists it_change_cis_co on public.it_change_cis(company_id);
create table if not exists public.it_change_approvals (
  change_id uuid not null references public.it_changes(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  name text, ok boolean not null, note text check (length(note) <= 1000), at timestamptz not null default now(),
  primary key (change_id, user_id)
);
create index if not exists it_change_approvals_co on public.it_change_approvals(company_id);
create index if not exists it_change_approvals_u on public.it_change_approvals(user_id);
alter table public.it_changes add column if not exists cab_needed int;
alter table public.it_changes add column if not exists pir text;
alter table public.it_changes add column if not exists pir_ok boolean;
alter table public.it_changes add column if not exists pir_at timestamptz;
alter table public.it_changes drop constraint if exists it_changes_pir_check;
alter table public.it_changes add constraint it_changes_pir_check check (pir is null or length(pir) <= 4000);
create or replace function public.it_change_cis_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.it_changes c where c.id = new.change_id and c.company_id = new.company_id)
     or not exists(select 1 from public.it_cis c where c.id = new.ci_id and c.company_id = new.company_id) then raise exception 'ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists it_change_cis_guard on public.it_change_cis;
create trigger it_change_cis_guard before insert or update on public.it_change_cis for each row execute function public.it_change_cis_guard();

-- the affected items (and what depends on them), other changes on the same items at the same time, freeze windows
create or replace function public.it_change_check(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c public.it_changes; imp jsonb := '[]'; r record; ids uuid[];
begin
  select * into c from public.it_changes where id = p_id;
  perform public.it_need(c.company_id);
  for r in select ci_id from public.it_change_cis where change_id = p_id loop imp := imp || public.it_ci_impact(r.ci_id); end loop;
  ids := array(select ci_id from public.it_change_cis where change_id = p_id) || array(select (x->>'id')::uuid from jsonb_array_elements(imp) x);
  return jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', ci.id, 'name', ci.name, 'criticality', ci.criticality)) from public.it_change_cis x join public.it_cis ci on ci.id = x.ci_id where x.change_id = p_id), '[]'),
    'impact', imp,
    'conflicts', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'title', o.title, 'starts_at', o.starts_at, 'ends_at', o.ends_at, 'status', o.status))
       from public.it_changes o where o.company_id = c.company_id and o.id <> p_id and o.status in ('submitted','approved')
        and c.starts_at is not null and o.starts_at is not null and tstzrange(o.starts_at, coalesce(o.ends_at, o.starts_at + interval '1 hour')) && tstzrange(c.starts_at, coalesce(c.ends_at, c.starts_at + interval '1 hour'))
        and exists(select 1 from public.it_change_cis oc where oc.change_id = o.id and oc.ci_id = any(ids))), '[]'),
    'freezes', coalesce((select jsonb_agg(jsonb_build_object('title', f.title, 'starts_at', f.starts_at, 'ends_at', f.ends_at)) from public.it_freezes f
       where f.company_id = c.company_id and c.starts_at is not null and tstzrange(f.starts_at, f.ends_at) && tstzrange(c.starts_at, coalesce(c.ends_at, c.starts_at + interval '1 hour'))), '[]'),
    'approvals', coalesce((select jsonb_agg(jsonb_build_object('name', a.name, 'ok', a.ok, 'note', a.note, 'at', a.at) order by a.at) from public.it_change_approvals a where a.change_id = p_id), '[]'));
end $$;

-- changes: submit (not into a freeze unless an emergency), the advisory board approves (as many approvers as the company sets;
-- a high-risk change needs the owner or the system admin among them; never the requester), carry out, review after
create or replace function public.it_change_step(p_id uuid, p_action text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.it_changes; st public.it_settings; n int; boss boolean;
begin
  select * into c from public.it_changes where id = p_id for update;
  if not found or c.company_id not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into st from public.it_settings where company_id = c.company_id;
  if p_action = 'submit' then
    if c.status <> 'draft' then raise exception 'التغيير مُرسل من قبل'; end if;
    if coalesce(btrim(c.plan), '') = '' or (c.kind <> 'standard' and coalesce(btrim(c.rollback), '') = '') then raise exception 'اكتب خطة التنفيذ وخطة التراجع'; end if;
    if c.kind <> 'emergency' and c.starts_at is not null and exists(select 1 from public.it_freezes f where f.company_id = c.company_id
         and tstzrange(f.starts_at, f.ends_at) && tstzrange(c.starts_at, coalesce(c.ends_at, c.starts_at + interval '1 hour'))) then
      raise exception 'الموعد في فترة تجميد التغييرات؛ اختر موعدا آخر أو اجعله تغييرا طارئا'; end if;
    update public.it_changes set status = case when kind = 'standard' then 'approved' else 'submitted' end,
           approver_name = case when kind = 'standard' then 'معتمد مسبقا (تغيير قياسي)' end, decided_at = case when kind = 'standard' then now() end,
           cab_needed = case when risk = 'high' then coalesce(st.cab_high, 1) else coalesce(st.cab_normal, 1) end where id = p_id;
  elsif p_action in ('approve','reject') then
    if c.status <> 'submitted' then raise exception 'التغيير ليس بانتظار الاعتماد'; end if;
    if c.requester = (select auth.uid()) and not public.has_role(c.company_id, array['owner']) then raise exception 'لا يعتمد صاحب التغيير تغييره'; end if;
    if p_action = 'reject' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    if exists(select 1 from public.it_change_approvals a where a.change_id = p_id and a.user_id = (select auth.uid())) then raise exception 'سجّلت قرارك على هذا التغيير من قبل'; end if;
    if p_action = 'approve' and c.risk = 'high' and coalesce(c.cab_needed, 1) <= 1 and not public.has_role(c.company_id, array['owner','admin']) then
      raise exception 'التغيير عالي الخطورة يعتمده المالك أو مدير النظام'; end if;
    insert into public.it_change_approvals(change_id, user_id, company_id, name, ok, note) values (p_id, (select auth.uid()), c.company_id, public.signer_name(c.company_id), p_action = 'approve', nullif(btrim(coalesce(p_note, '')), ''));
    if p_action = 'reject' then
      update public.it_changes set status = 'rejected', approver_name = public.signer_name(c.company_id), decided_at = now(), decision_note = btrim(p_note) where id = p_id;
      return;
    end if;
    select count(*), bool_or(public.it_is_team(c.company_id, a.user_id) and exists(select 1 from public.members m where m.company_id = c.company_id and m.user_id = a.user_id
             and (m.role in ('owner','admin') or coalesce(m.extra_roles, '{}') && array['owner','admin'])))
      into n, boss from public.it_change_approvals a where a.change_id = p_id and a.ok;
    if n >= coalesce(c.cab_needed, 1) and (c.risk <> 'high' or boss) then
      update public.it_changes set status = 'approved', decided_at = now(), decision_note = nullif(btrim(coalesce(p_note, '')), ''),
             approver_name = (select string_agg(a.name, '، ' order by a.at) from public.it_change_approvals a where a.change_id = p_id and a.ok) where id = p_id;
    else
      update public.it_changes set approver_name = (select string_agg(a.name, '، ' order by a.at) from public.it_change_approvals a where a.change_id = p_id and a.ok) || ' (' || n || '/' || coalesce(c.cab_needed, 1) || ')' where id = p_id;
    end if;
  elsif p_action in ('done','failed','cancelled') then
    if p_action <> 'cancelled' and c.status <> 'approved' then raise exception 'لا يُنفذ تغيير قبل اعتماده'; end if;
    update public.it_changes set status = p_action, result_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  else raise exception 'إجراء غير معروف'; end if;
end $$;
-- the review after a change was carried out (or failed): did it reach its aim
create or replace function public.it_change_pir(p_id uuid, p_ok boolean, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare c public.it_changes;
begin
  select * into c from public.it_changes where id = p_id;
  perform public.it_need(c.company_id);
  if c.status not in ('done','failed') then raise exception 'المراجعة بعد التنفيذ'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب نتيجة المراجعة'; end if;
  update public.it_changes set pir = left(btrim(p_note), 4000), pir_ok = coalesce(p_ok, false), pir_at = now() where id = p_id;
end $$;

/* ===================== 9. the device's whole life: one device = IT row + HR custody + finance fixed asset ===================== */
alter table public.it_assets drop constraint if exists it_assets_status_check;
alter table public.it_assets add constraint it_assets_status_check check (status in ('ordered','in_stock','assigned','repair','retired','lost','disposed'));
alter table public.it_assets add column if not exists po_id uuid references public.purchase_orders(id) on delete set null;
alter table public.it_assets add column if not exists fixed_asset_id uuid references public.fixed_assets(id) on delete set null;
alter table public.it_assets add column if not exists custody_id uuid references public.custody_items(id) on delete set null;
alter table public.it_assets add column if not exists disposed_on date;
alter table public.it_assets add column if not exists disposal_method text;
alter table public.it_assets add column if not exists wipe_ref text;
alter table public.it_assets add column if not exists last_audit_on date;
alter table public.it_assets add column if not exists hostname text;
alter table public.it_assets add column if not exists os text;
alter table public.it_assets add column if not exists os_version text;
alter table public.it_assets add column if not exists encrypted boolean;
alter table public.it_assets add column if not exists av_ok boolean;
alter table public.it_assets add column if not exists mdm boolean;
alter table public.it_assets add column if not exists byod boolean not null default false;
alter table public.it_assets add column if not exists last_patch_on date;
alter table public.it_assets add column if not exists last_seen_on date;
alter table public.it_assets drop constraint if exists it_assets_more_check;
alter table public.it_assets add constraint it_assets_more_check check ((disposal_method is null or disposal_method in ('sold','recycled','donated','destroyed','returned_vendor'))
  and (wipe_ref is null or length(wipe_ref) <= 120) and (hostname is null or length(hostname) <= 120) and (os is null or length(os) <= 60) and (os_version is null or length(os_version) <= 60));
create index if not exists it_assets_po on public.it_assets(po_id);
create index if not exists it_assets_fa on public.it_assets(fixed_asset_id);
create index if not exists it_assets_custody on public.it_assets(custody_id);
create index if not exists it_assets_co on public.it_assets(company_id, status);

create table if not exists public.it_asset_events (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  asset_id uuid not null references public.it_assets(id) on delete cascade,
  kind text not null check (kind in ('ordered','received','assigned','returned','repair_out','repair_in','maintenance','audit','disposed','lost','found','note')),
  employee_id uuid references public.employees(id) on delete set null,
  cost numeric(14,2) check (cost is null or cost >= 0),
  note text check (length(note) <= 1000),
  sign_id uuid references public.signature_requests(id) on delete set null,
  by_name text, at timestamptz not null default now()
);
create index if not exists it_asset_events_a on public.it_asset_events(asset_id, at);
create index if not exists it_asset_events_co on public.it_asset_events(company_id, at);
create index if not exists it_asset_events_emp on public.it_asset_events(employee_id);
create index if not exists it_asset_events_sign on public.it_asset_events(sign_id);

-- who holds a device and whether it is disposed of changes only through the hand-over / return / disposal steps (they keep custody in step)
create or replace function public.it_assets_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('waad.it_life', true), '') = '1' then return new; end if;
  if tg_op = 'INSERT' then
    if new.status in ('disposed') then raise exception 'سجّل الجهاز أولا ثم أتلفه من «إتلاف»'; end if;
    return new;
  end if;
  if new.employee_id is distinct from old.employee_id or (new.status <> old.status and (new.status in ('assigned','disposed') or old.status in ('assigned','disposed')))
     or new.custody_id is distinct from old.custody_id or new.fixed_asset_id is distinct from old.fixed_asset_id then
    raise exception 'استخدم أزرار «تسليم» و«استرجاع» و«إتلاف» لتغيير حامل الجهاز أو حالته'; end if;
  return new;
end $$;
drop trigger if exists it_assets_guard on public.it_assets;
create trigger it_assets_guard before insert or update on public.it_assets for each row execute function public.it_assets_guard();

create or replace function public.it_kind_name(p_kind text, p_en boolean default false) returns text language sql immutable set search_path = public as $$
  select case p_kind when 'laptop' then case when p_en then 'Laptop' else 'حاسب محمول (لابتوب)' end when 'desktop' then case when p_en then 'Desktop computer' else 'جهاز كمبيوتر مكتبي' end
    when 'phone' then case when p_en then 'Mobile phone' else 'جوال' end when 'tablet' then case when p_en then 'Tablet' else 'جهاز لوحي (تابلت)' end
    when 'monitor' then case when p_en then 'Computer monitor' else 'شاشة كمبيوتر' end when 'printer' then case when p_en then 'Printer' else 'طابعة' end
    else case when p_en then 'IT device' else 'جهاز تقنية معلومات' end end
$$;
create or replace function public.it_life_on() returns void language sql security definer set search_path = public as $$ select set_config('waad.it_life', '1', true) $$;
create or replace function public.it_life_off() returns void language sql security definer set search_path = public as $$ select set_config('waad.it_life', '', true) $$;

-- hand over: the employee's custody (seen by HR at clearance) and, if the company wants it, a signature request in «توقيعاتي»
create or replace function public.it_asset_assign(p_asset uuid, p_emp uuid, p_note text default null, p_sign boolean default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.it_assets; e public.employees; cid uuid; sid uuid; sign boolean;
begin
  select * into a from public.it_assets where id = p_asset for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(a.company_id);
  select * into e from public.employees where id = p_emp and company_id = a.company_id;
  if not found then raise exception 'الموظف ليس في منشأتك'; end if;
  if e.end_date is not null and e.end_date < public.riyadh_today() then raise exception 'انتهت خدمة الموظف'; end if;
  if a.status not in ('in_stock','repair') then raise exception 'الجهاز ليس متاحا للتسليم (استرجعه أولا)'; end if;
  insert into public.custody_items(company_id, employee_id, name, name_en, serial, value, issued_on, note)
  values (a.company_id, p_emp, left(public.it_kind_name(a.kind) || ' ' || a.tag, 200), left(public.it_kind_name(a.kind, true) || ' ' || a.tag, 200), a.serial, a.cost, public.riyadh_today(),
          left('جهاز تقنية المعلومات ' || a.tag || coalesce(' · ' || nullif(btrim(concat_ws(' ', a.brand, a.model)), ''), ''), 500)) returning id into cid;
  sign := coalesce(p_sign, (select sign_handover from public.it_settings where company_id = a.company_id), true);
  if sign then
    insert into public.signature_requests(company_id, employee_id, kind, ref_id, title, body)
    values (a.company_id, p_emp, 'custody', a.id, left('استلام جهاز ' || a.tag, 200),
            left('أقر أنا ' || e.full_name || ' باستلام ' || public.it_kind_name(a.kind) || ' رقم ' || a.tag || coalesce(' (' || nullif(btrim(concat_ws(' ', a.brand, a.model)), '') || ')', '')
                 || coalesce('، الرقم التسلسلي ' || a.serial, '') || '، وأتعهد بالمحافظة عليه واستخدامه للعمل وفق سياسة استخدام الأجهزة، وإعادته عند الطلب أو عند انتهاء خدمتي.', 4000))
    returning id into sid;
  end if;
  perform public.it_life_on();
  update public.it_assets set employee_id = p_emp, assigned_on = public.riyadh_today(), status = 'assigned', custody_id = cid where id = p_asset;
  update public.fixed_assets set custodian_id = p_emp where id = a.fixed_asset_id;
  perform public.it_life_off();
  insert into public.it_asset_events(company_id, asset_id, kind, employee_id, note, sign_id, by_name) values (a.company_id, p_asset, 'assigned', p_emp, nullif(btrim(coalesce(p_note, '')), ''), sid, public.signer_name(a.company_id));
  return jsonb_build_object('custody', cid, 'sign', sid);
end $$;
-- return: custody marked returned (the HR clearance sees it), the device back to stock or to repair
create or replace function public.it_asset_return(p_asset uuid, p_damaged boolean default false, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare a public.it_assets;
begin
  select * into a from public.it_assets where id = p_asset for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(a.company_id);
  if a.status <> 'assigned' then raise exception 'الجهاز ليس مسلّما لموظف'; end if;
  perform public.it_life_on();
  update public.it_assets set status = case when p_damaged then 'repair' else 'in_stock' end, employee_id = null, assigned_on = null, custody_id = null where id = p_asset;
  update public.fixed_assets set custodian_id = null where id = a.fixed_asset_id;
  perform public.it_life_off();
  update public.custody_items set status = 'returned', returned_on = greatest(issued_on, public.riyadh_today()) where id = a.custody_id and status = 'held';
  insert into public.it_asset_events(company_id, asset_id, kind, employee_id, note, by_name)
  values (a.company_id, p_asset, 'returned', a.employee_id, nullif(btrim(concat_ws(' · ', case when p_damaged then 'به تلف' end, nullif(btrim(coalesce(p_note, '')), ''))), ''), public.signer_name(a.company_id));
end $$;
-- HR's clearance returns the custody → the device comes back to IT stock (the other direction)
create or replace function public.it_custody_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare a public.it_assets;
begin
  if new.status = old.status or new.status = 'held' then return null; end if;
  select * into a from public.it_assets where custody_id = new.id and status = 'assigned';
  if not found then return null; end if;
  perform public.it_life_on();
  update public.it_assets set status = case when new.status = 'lost' then 'lost' else 'in_stock' end, employee_id = null, assigned_on = null, custody_id = null where id = a.id;
  perform public.it_life_off();
  insert into public.it_asset_events(company_id, asset_id, kind, employee_id, note, by_name)
  values (a.company_id, a.id, case when new.status = 'lost' then 'lost' else 'returned' end, a.employee_id, 'من عهد الموارد البشرية', public.signer_name(a.company_id));
  return null;
end $$;
drop trigger if exists it_custody_trg on public.custody_items;
create trigger it_custody_trg after update of status on public.custody_items for each row execute function public.it_custody_trg();

-- repair out / back, maintenance with its cost, lost, found, a note
create or replace function public.it_asset_event(p_asset uuid, p_kind text, p_cost numeric default null, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare a public.it_assets;
begin
  select * into a from public.it_assets where id = p_asset for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(a.company_id);
  if p_kind not in ('repair_out','repair_in','maintenance','lost','found','note','received') then raise exception 'إجراء غير معروف'; end if;
  if a.status = 'disposed' then raise exception 'الجهاز متلف'; end if;
  if p_kind = 'repair_out' and a.status not in ('in_stock','assigned') then raise exception 'الجهاز ليس متاحا'; end if;
  if p_kind = 'repair_in' and a.status <> 'repair' then raise exception 'الجهاز ليس في الصيانة'; end if;
  if p_kind = 'found' and a.status <> 'lost' then raise exception 'الجهاز ليس مفقودا'; end if;
  if p_kind = 'received' and a.status <> 'ordered' then raise exception 'الجهاز ليس قيد الطلب'; end if;
  if p_kind = 'note' and length(btrim(coalesce(p_note, ''))) < 2 then raise exception 'اكتب الملاحظة'; end if;
  perform public.it_life_on();
  if p_kind = 'repair_out' then update public.it_assets set status = 'repair' where id = p_asset;
  elsif p_kind = 'repair_in' then update public.it_assets set status = case when employee_id is not null then 'assigned' else 'in_stock' end where id = p_asset;
  elsif p_kind = 'received' then update public.it_assets set status = 'in_stock', purchased_on = coalesce(purchased_on, public.riyadh_today()) where id = p_asset;
  elsif p_kind = 'found' then update public.it_assets set status = 'in_stock' where id = p_asset;
  elsif p_kind = 'lost' then
    update public.it_assets set status = 'lost', employee_id = null, assigned_on = null, custody_id = null where id = p_asset;
    update public.custody_items set status = 'lost' where id = a.custody_id and status = 'held';
  end if;
  perform public.it_life_off();
  insert into public.it_asset_events(company_id, asset_id, kind, employee_id, cost, note, by_name)
  values (a.company_id, p_asset, p_kind, a.employee_id, case when p_cost > 0 then round(p_cost, 2) end, nullif(left(btrim(coalesce(p_note, '')), 1000), ''), public.signer_name(a.company_id));
end $$;
-- disposal: never while someone holds it; a device that stores data needs the data-wipe certificate number
create or replace function public.it_asset_dispose(p_asset uuid, p_method text, p_wipe_ref text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.it_assets; fa text;
begin
  select * into a from public.it_assets where id = p_asset for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(a.company_id);
  if a.status in ('assigned','disposed') then raise exception 'استرجع الجهاز قبل إتلافه'; end if;
  if coalesce(p_method, '') not in ('sold','recycled','donated','destroyed','returned_vendor') then raise exception 'اختر طريقة التخلص'; end if;
  if a.kind in ('laptop','desktop','phone','tablet','server','storage','printer','network') and length(btrim(coalesce(p_wipe_ref, ''))) < 2 then
    raise exception 'اكتب رقم شهادة مسح البيانات قبل التخلص من جهاز يحفظ بيانات'; end if;
  perform public.it_life_on();
  update public.it_assets set status = 'disposed', disposed_on = public.riyadh_today(), disposal_method = p_method, wipe_ref = nullif(left(btrim(coalesce(p_wipe_ref, '')), 120), '') where id = p_asset;
  perform public.it_life_off();
  insert into public.it_asset_events(company_id, asset_id, kind, note, by_name) values (a.company_id, p_asset, 'disposed', nullif(left(concat_ws(' · ', p_method, nullif(btrim(coalesce(p_wipe_ref, '')), ''), nullif(btrim(coalesce(p_note, '')), '')), 1000), ''), public.signer_name(a.company_id));
  select code into fa from public.fixed_assets where id = a.fixed_asset_id and status = 'active';
  return jsonb_build_object('fixed_asset_to_dispose', fa);   -- finance disposes the book value on its own screen (gain or loss is its entry)
end $$;
-- devices received from a purchase order (IT does not read purchasing otherwise: only the numbers and supplier names here)
create or replace function public.it_po_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'date', o.date, 'party', p.name, 'total', o.total, 'status', o.status) order by o.date desc)
    from (select * from public.purchase_orders o where o.company_id = p_company and o.status <> 'cancelled' and o.date >= public.riyadh_today() - 365 order by o.date desc limit 200) o
    left join public.parties p on p.id = o.party_id), '[]');
end $$;
create or replace function public.it_assets_receive(p_company uuid, p_po uuid, p_rows jsonb) returns int language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0; d date; aid uuid;
begin
  perform public.it_need(p_company);
  if p_po is not null then
    select date into d from public.purchase_orders where id = p_po and company_id = p_company;
    if not found then raise exception 'أمر الشراء ليس في منشأتك'; end if;
  end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 500 then raise exception 'من 1 إلى 500 جهاز'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    insert into public.it_assets(company_id, tag, kind, brand, model, serial, cost, purchased_on, warranty_until, status, po_id)
    values (p_company, btrim(r->>'tag'), coalesce(nullif(r->>'kind', ''), 'laptop'), nullif(btrim(r->>'brand'), ''), nullif(btrim(r->>'model'), ''), nullif(btrim(r->>'serial'), ''),
            nullif(r->>'cost', '')::numeric, coalesce(nullif(r->>'purchased_on', '')::date, d, public.riyadh_today()), nullif(r->>'warranty_until', '')::date,
            case when coalesce((r->>'ordered')::boolean, false) then 'ordered' else 'in_stock' end, p_po) returning id into aid;
    insert into public.it_asset_events(company_id, asset_id, kind, cost, note, by_name)
    values (p_company, aid, case when coalesce((r->>'ordered')::boolean, false) then 'ordered' else 'received' end, nullif(r->>'cost', '')::numeric,
            (select 'أمر الشراء ' || no from public.purchase_orders where id = p_po), public.signer_name(p_company));
    n := n + 1;
  end loop;
  return n;
exception when unique_violation then raise exception 'رقم جهاز مكرر';
end $$;
-- finance: put the device in the fixed-asset register (no entry: the purchase bill already booked it), or link an existing one
create or replace function public.it_asset_capitalize(p_asset uuid, p_life_months int, p_category text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.it_assets; fid uuid;
begin
  select * into a from public.it_assets where id = p_asset for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.require_fin(a.company_id, 'je');
  if a.fixed_asset_id is not null then raise exception 'الجهاز مسجل في الأصول الثابتة'; end if;
  if coalesce(a.cost, 0) <= 0 then raise exception 'سجّل تكلفة الجهاز أولا'; end if;
  fid := public.asset_save(a.company_id, jsonb_build_object('code', 'IT-' || a.tag, 'name', left(public.it_kind_name(a.kind) || ' ' || a.tag || coalesce(' ' || nullif(btrim(concat_ws(' ', a.brand, a.model)), ''), ''), 200),
           'name_en', left(public.it_kind_name(a.kind, true) || ' ' || a.tag, 200), 'category', coalesce(nullif(btrim(p_category), ''), 'تقنية المعلومات'), 'acquire_date', least(coalesce(a.purchased_on, public.riyadh_today()), current_date),
           'cost', a.cost, 'salvage', 0, 'life_months', p_life_months));
  update public.fixed_assets set custodian_id = a.employee_id, serial_no = left(a.serial, 60), location = left(a.location, 120) where id = fid;
  perform public.it_life_on();
  update public.it_assets set fixed_asset_id = fid where id = p_asset;
  perform public.it_life_off();
  return fid;
end $$;
create or replace function public.it_asset_link_fa(p_asset uuid, p_fa uuid) returns void language plpgsql security definer set search_path = public as $$
declare a public.it_assets;
begin
  select * into a from public.it_assets where id = p_asset for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.require_fin(a.company_id, 'je');
  if p_fa is not null and not exists(select 1 from public.fixed_assets f where f.id = p_fa and f.company_id = a.company_id) then raise exception 'الأصل ليس في منشأتك'; end if;
  if p_fa is not null and exists(select 1 from public.it_assets x where x.fixed_asset_id = p_fa and x.id <> p_asset) then raise exception 'الأصل مرتبط بجهاز آخر'; end if;
  perform public.it_life_on();
  update public.it_assets set fixed_asset_id = p_fa where id = p_asset;
  perform public.it_life_off();
end $$;
-- the finance side of the IT devices for the IT team: code, book status, cost and depreciation so far
create or replace function public.it_asset_book(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('asset_id', a.id, 'code', f.code, 'status', f.status, 'cost', f.cost,
      'depreciated', coalesce((select sum(d.amount) from public.asset_depreciation d where d.asset_id = f.id), 0)))
    from public.it_assets a join public.fixed_assets f on f.id = a.fixed_asset_id where a.company_id = p_company), '[]');
end $$;
-- the history of one device: events + the hand-over signature state
create or replace function public.it_asset_history(p_asset uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.it_assets where id = p_asset;
  perform public.it_need(c);
  return coalesce((select jsonb_agg(jsonb_build_object('kind', e.kind, 'at', e.at, 'by', e.by_name, 'note', e.note, 'cost', e.cost, 'employee', em.full_name,
      'sign', case when s.id is null then null else s.status end, 'signed_at', s.signed_at) order by e.at desc)
    from public.it_asset_events e left join public.employees em on em.id = e.employee_id left join public.signature_requests s on s.id = e.sign_id where e.asset_id = p_asset), '[]');
end $$;

-- periodic count: scan the barcode / QR of each tag (or type it); what was not found is listed at the end
create table if not exists public.it_audits (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 120),
  location text check (length(location) <= 120),
  status text not null default 'open' check (status in ('open','closed')),
  by_name text, started_at timestamptz not null default now(), closed_at timestamptz
);
create index if not exists it_audits_co on public.it_audits(company_id, started_at desc);
create table if not exists public.it_audit_lines (
  audit_id uuid not null references public.it_audits(id) on delete cascade,
  asset_id uuid not null references public.it_assets(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  seen_at timestamptz not null default now(), by_name text,
  primary key (audit_id, asset_id)
);
create index if not exists it_audit_lines_a on public.it_audit_lines(asset_id);
create index if not exists it_audit_lines_co on public.it_audit_lines(company_id);
create or replace function public.it_audit_scan(p_audit uuid, p_code text) returns jsonb language plpgsql security definer set search_path = public as $$
declare au public.it_audits; a public.it_assets; v text := btrim(coalesce(p_code, '')); dup boolean;
begin
  select * into au from public.it_audits where id = p_audit;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(au.company_id);
  if au.status <> 'open' then raise exception 'الجرد مغلق'; end if;
  select * into a from public.it_assets where company_id = au.company_id and (lower(tag) = lower(v) or (serial is not null and lower(serial) = lower(v))) order by (lower(tag) = lower(v)) desc limit 1;
  if not found then return jsonb_build_object('found', false, 'code', v); end if;
  dup := exists(select 1 from public.it_audit_lines where audit_id = p_audit and asset_id = a.id);
  if not dup then
    insert into public.it_audit_lines(audit_id, asset_id, company_id, by_name) values (p_audit, a.id, au.company_id, public.signer_name(au.company_id));
    update public.it_assets set last_audit_on = public.riyadh_today() where id = a.id;
    insert into public.it_asset_events(company_id, asset_id, kind, note, by_name) values (au.company_id, a.id, 'audit', au.title, public.signer_name(au.company_id));
  end if;
  return jsonb_build_object('found', true, 'again', dup, 'id', a.id, 'tag', a.tag, 'kind', a.kind, 'status', a.status, 'location', a.location,
                            'employee', (select full_name from public.employees where id = a.employee_id), 'model', concat_ws(' ', a.brand, a.model));
end $$;
create or replace function public.it_audit_close(p_audit uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare au public.it_audits;
begin
  select * into au from public.it_audits where id = p_audit for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(au.company_id);
  update public.it_audits set status = 'closed', closed_at = now() where id = p_audit and status = 'open';
  return public.it_audit_missing(p_audit);
end $$;
create or replace function public.it_audit_missing(p_audit uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare au public.it_audits;
begin
  select * into au from public.it_audits where id = p_audit;
  perform public.it_need(au.company_id);
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'tag', a.tag, 'kind', a.kind, 'status', a.status, 'location', a.location,
      'employee', (select full_name from public.employees where id = a.employee_id)) order by a.tag)
    from public.it_assets a where a.company_id = au.company_id and a.status in ('in_stock','assigned','repair')
      and (au.location is null or a.location is null or lower(a.location) = lower(au.location))
      and not exists(select 1 from public.it_audit_lines l where l.audit_id = p_audit and l.asset_id = a.id)), '[]');
end $$;

/* ===================== 10. licences (SAM), installs, usage ===================== */
alter table public.it_software add column if not exists license_type text not null default 'user';
alter table public.it_software add column if not exists unit_cost numeric(14,2);
alter table public.it_software add column if not exists cost_center_id uuid references public.cost_centers(id) on delete set null;
alter table public.it_software add column if not exists reclaim_days int not null default 90;
alter table public.it_software add column if not exists vendor_id uuid;
alter table public.it_software add column if not exists agreement_id uuid references public.agreements(id) on delete set null;
alter table public.it_software drop constraint if exists it_software_lic_check;
alter table public.it_software add constraint it_software_lic_check check (license_type in ('user','device','core','concurrent','site','subscription')
  and (unit_cost is null or unit_cost >= 0) and reclaim_days between 7 and 730);
create index if not exists it_software_cc on public.it_software(cost_center_id);
create index if not exists it_software_vendor on public.it_software(vendor_id);
create index if not exists it_software_ag on public.it_software(agreement_id);
alter table public.it_software_users add column if not exists last_used_on date;
alter table public.it_software_users add column if not exists asset_id uuid references public.it_assets(id) on delete set null;
create index if not exists it_software_users_asset on public.it_software_users(asset_id);
create table if not exists public.it_installs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  asset_id uuid not null references public.it_assets(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 200),
  version text not null default '' check (length(version) <= 60),
  publisher text check (length(publisher) <= 120),
  software_id uuid references public.it_software(id) on delete set null,
  seen_on date not null default current_date,
  unique (asset_id, name, version)
);
create index if not exists it_installs_co on public.it_installs(company_id);
create index if not exists it_installs_sw on public.it_installs(software_id);
create or replace function public.it_sw_match(p_company uuid, p_name text) returns uuid language sql stable security definer set search_path = public as $$
  select s.id from public.it_software s where s.company_id = p_company and s.active and (lower(s.name) = lower(btrim(p_name)) or lower(btrim(p_name)) like lower(s.name) || '%')
   order by (lower(s.name) = lower(btrim(p_name))) desc, length(s.name) desc limit 1
$$;
create or replace function public.it_asset_match(p_company uuid, p_row jsonb) returns uuid language sql stable security definer set search_path = public as $$
  select a.id from public.it_assets a where a.company_id = p_company and a.status <> 'disposed'
     and (lower(a.tag) = lower(btrim(coalesce(p_row->>'tag', ''))) or (a.serial is not null and lower(a.serial) = lower(btrim(coalesce(p_row->>'serial', ''))))
          or (a.hostname is not null and lower(a.hostname) = lower(btrim(coalesce(p_row->>'hostname', p_row->>'host', '')))))
   order by (lower(a.tag) = lower(btrim(coalesce(p_row->>'tag', '')))) desc limit 1
$$;
-- installs from the customer's own inventory / MDM export (CSV turned into rows in the browser)
create or replace function public.it_installs_import(p_company uuid, p_rows jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; aid uuid; n int := 0; miss int := 0; unl int := 0; sw uuid;
begin
  perform public.it_need(p_company);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 20000 then raise exception 'حتى 20000 سطر'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    aid := public.it_asset_match(p_company, r);
    if aid is null or length(btrim(coalesce(r->>'name', ''))) = 0 then miss := miss + 1; continue; end if;
    sw := public.it_sw_match(p_company, r->>'name'); if sw is null then unl := unl + 1; end if;
    insert into public.it_installs(company_id, asset_id, name, version, publisher, software_id, seen_on)
    values (p_company, aid, left(btrim(r->>'name'), 200), left(btrim(coalesce(r->>'version', '')), 60), nullif(left(btrim(coalesce(r->>'publisher', '')), 120), ''), sw,
            coalesce(case when r->>'seen_on' ~ '^\d{4}-\d{2}-\d{2}$' then (r->>'seen_on')::date end, public.riyadh_today()))
    on conflict (asset_id, name, version) do update set seen_on = excluded.seen_on, software_id = excluded.software_id, publisher = coalesce(excluded.publisher, it_installs.publisher);
    n := n + 1;
  end loop;
  return jsonb_build_object('imported', n, 'unmatched_devices', miss, 'unlicensed', unl);
end $$;
-- last use per person (from the product's own admin report): email or employee number + date
create or replace function public.it_usage_import(p_software uuid, p_rows jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.it_software; r jsonb; emp uuid; n int := 0; miss int := 0;
begin
  select * into s from public.it_software where id = p_software;
  perform public.it_need(s.company_id);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 20000 then raise exception 'حتى 20000 سطر'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    select e.id into emp from public.employees e left join public.members m on m.employee_id = e.id and m.company_id = e.company_id left join auth.users u on u.id = m.user_id
     where e.company_id = s.company_id and (e.emp_no = btrim(coalesce(r->>'emp_no', '')) or lower(e.email) = lower(btrim(coalesce(r->>'email', ''))) or lower(u.email) = lower(btrim(coalesce(r->>'email', '')))) limit 1;
    if emp is null or coalesce(r->>'last_used', '') !~ '^\d{4}-\d{2}-\d{2}' then miss := miss + 1; continue; end if;
    update public.it_software_users set last_used_on = left(r->>'last_used', 10)::date where software_id = p_software and employee_id = emp;
    if found then n := n + 1; else miss := miss + 1; end if;
  end loop;
  return jsonb_build_object('updated', n, 'unmatched', miss);
end $$;
-- licence position: owned vs used (per user, per device, …), seats not used for the product's reclaim days, unlicensed installs
create or replace function public.it_sam_report(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  perform public.it_need(p_company);
  return jsonb_build_object('software', coalesce((select jsonb_agg(x order by x->>'name') from (
      select jsonb_build_object('id', s.id, 'name', s.name, 'type', s.license_type, 'seats', s.seats,
        'users', (select count(*) from public.it_software_users u where u.software_id = s.id),
        'devices', (select count(distinct i.asset_id) from public.it_installs i where i.software_id = s.id),
        'used', case when s.license_type = 'device' then (select count(distinct i.asset_id) from public.it_installs i where i.software_id = s.id) else (select count(*) from public.it_software_users u where u.software_id = s.id) end,
        'idle', (select coalesce(jsonb_agg(jsonb_build_object('employee', u.employee_id, 'name', e.full_name, 'last_used', u.last_used_on, 'left', e.end_date is not null)), '[]')
                   from public.it_software_users u join public.employees e on e.id = u.employee_id
                  where u.software_id = s.id and (e.end_date is not null or coalesce(u.last_used_on, u.since) < td - s.reclaim_days)),
        'seat_cost', coalesce(s.unit_cost, case when coalesce(s.seats, 0) > 0 and s.cost is not null then round(case s.billing when 'monthly' then s.cost * 12 else s.cost end / s.seats, 2) end),
        'year_cost', case s.billing when 'monthly' then coalesce(s.cost, 0) * 12 when 'yearly' then coalesce(s.cost, 0) else 0 end, 'renews_on', s.renews_on) x
      from public.it_software s where s.company_id = p_company and s.active and s.kind <> 'domain') z), '[]'),
    'unlicensed', coalesce((select jsonb_agg(jsonb_build_object('name', i.name, 'devices', i.n) order by i.n desc) from (
        select name, count(distinct asset_id) n from public.it_installs where company_id = p_company and software_id is null group by name order by 2 desc limit 100) i), '[]'));
end $$;
create or replace function public.it_sam_reclaim(p_software uuid, p_emps uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare c uuid; n int;
begin
  select company_id into c from public.it_software where id = p_software;
  perform public.it_need(c);
  delete from public.it_software_users where software_id = p_software and employee_id = any(coalesce(p_emps, '{}'));
  get diagnostics n = row_count;
  return n;
end $$;

-- endpoint compliance from the customer's MDM / antivirus export: encryption, antivirus, last patch, last seen
create or replace function public.it_endpoints_import(p_company uuid, p_rows jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; aid uuid; n int := 0; miss int := 0;
  b constant text := '^(1|true|yes|y|نعم|enabled|on|encrypted|protected|ok)$';
begin
  perform public.it_need(p_company);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 20000 then raise exception 'حتى 20000 سطر'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    aid := public.it_asset_match(p_company, r);
    if aid is null then miss := miss + 1; continue; end if;
    update public.it_assets set os = coalesce(nullif(left(btrim(coalesce(r->>'os', '')), 60), ''), os), os_version = coalesce(nullif(left(btrim(coalesce(r->>'os_version', '')), 60), ''), os_version),
           encrypted = case when r ? 'encrypted' then lower(btrim(r->>'encrypted')) ~ b else encrypted end,
           av_ok = case when r ? 'av' then lower(btrim(r->>'av')) ~ b else av_ok end,
           mdm = case when r ? 'mdm' then lower(btrim(r->>'mdm')) ~ b else coalesce(mdm, true) end,
           last_patch_on = coalesce(case when r->>'patched_on' ~ '^\d{4}-\d{2}-\d{2}' then left(r->>'patched_on', 10)::date end, last_patch_on),
           last_seen_on = coalesce(case when r->>'last_seen' ~ '^\d{4}-\d{2}-\d{2}' then left(r->>'last_seen', 10)::date end, last_seen_on),
           hostname = coalesce(hostname, nullif(left(btrim(coalesce(r->>'hostname', '')), 120), ''))
     where id = aid;
    n := n + 1;
  end loop;
  return jsonb_build_object('updated', n, 'unmatched', miss);
end $$;
create or replace function public.it_endpoint_report(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare pd int := coalesce((select patch_days from public.it_settings where company_id = p_company), 30); td date := public.riyadh_today();
begin
  perform public.it_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'tag', a.tag, 'kind', a.kind, 'os', concat_ws(' ', a.os, a.os_version), 'employee', e.full_name, 'byod', a.byod,
      'encrypted', a.encrypted, 'av', a.av_ok, 'mdm', a.mdm, 'patched', a.last_patch_on, 'seen', a.last_seen_on,
      'issues', array_remove(array[case when a.encrypted is not true then 'encryption' end, case when a.av_ok is not true then 'antivirus' end,
                 case when a.last_patch_on is null or a.last_patch_on < td - pd then 'patch' end, case when a.mdm is not true and not a.byod then 'mdm' end], null)) order by a.tag)
    from public.it_assets a left join public.employees e on e.id = a.employee_id
   where a.company_id = p_company and a.kind in ('laptop','desktop','phone','tablet','server') and a.status in ('in_stock','assigned','repair')), '[]');
end $$;

/* ===================== 11. certificates and domains ===================== */
create table if not exists public.it_certs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null default 'ssl' check (kind in ('ssl','code_signing','zatca','domain','dns','email','other')),
  name text not null check (length(btrim(name)) between 2 and 200),
  issuer text check (length(issuer) <= 120),
  ci_id uuid references public.it_cis(id) on delete set null,
  location text check (length(location) <= 200),
  issued_on date, expires_on date not null,
  auto_renew boolean not null default false,
  owner_emp uuid references public.employees(id) on delete set null,
  notes text check (length(notes) <= 2000),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists it_certs_co on public.it_certs(company_id, expires_on);
create index if not exists it_certs_ci on public.it_certs(ci_id);
create index if not exists it_certs_owner on public.it_certs(owner_emp);

/* ===================== 12. access governance: systems, levels, temporary and privileged access, Waad itself ===================== */
create table if not exists public.it_systems (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  owner_emp uuid references public.employees(id) on delete set null,
  levels text[] not null default '{}',
  privileged text[] not null default '{}',
  review_days int not null default 90 check (review_days between 7 and 730),
  priv_review_days int not null default 30 check (priv_review_days between 7 and 365),
  is_waad boolean not null default false,
  ci_id uuid references public.it_cis(id) on delete set null,
  description text check (length(description) <= 1000),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create unique index if not exists it_systems_waad on public.it_systems(company_id) where is_waad;
create index if not exists it_systems_owner on public.it_systems(owner_emp);
create index if not exists it_systems_ci on public.it_systems(ci_id);
alter table public.it_catalog drop constraint if exists it_catalog_system_fk;
alter table public.it_catalog add constraint it_catalog_system_fk foreign key (system_id) references public.it_systems(id) on delete set null;
create index if not exists it_catalog_system on public.it_catalog(system_id);
alter table public.it_access add column if not exists system_id uuid references public.it_systems(id) on delete set null;
alter table public.it_access add column if not exists privileged boolean not null default false;
alter table public.it_access add column if not exists expires_on date;
alter table public.it_access add column if not exists ticket_id uuid references public.it_tickets(id) on delete set null;
alter table public.it_access add column if not exists revoke_reason text;
alter table public.it_access drop constraint if exists it_access_more_check;
alter table public.it_access add constraint it_access_more_check check ((revoke_reason is null or length(revoke_reason) <= 500) and (expires_on is null or expires_on >= granted_on));
create index if not exists it_access_system on public.it_access(system_id);
create index if not exists it_access_ticket on public.it_access(ticket_id);
create index if not exists it_access_exp on public.it_access(expires_on) where revoked_on is null and expires_on is not null;
-- the system's name and whether the level is privileged come from the systems list
create or replace function public.it_access_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare s public.it_systems;
begin
  if not exists(select 1 from public.employees e where e.id = new.employee_id and e.company_id = new.company_id) then raise exception 'الموظف ليس في منشأتك'; end if;
  if new.system_id is not null then
    select * into s from public.it_systems where id = new.system_id and company_id = new.company_id;
    if not found then raise exception 'النظام ليس في منشأتك'; end if;
    new.system := s.name;
    new.privileged := new.privileged or coalesce(new.level = any(s.privileged), false);
  end if;
  return new;
end $$;
drop trigger if exists it_access_trg on public.it_access;
create trigger it_access_trg before insert or update on public.it_access for each row execute function public.it_access_trg();
-- a catalog access request, once done, is recorded as the employee's access (with its end date when it is temporary)
create or replace function public.it_grant_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare c public.it_catalog; d int;
begin
  if new.status <> 'resolved' or old.status = 'resolved' or new.catalog_id is null or new.employee_id is null then return null; end if;
  select * into c from public.it_catalog where id = new.catalog_id;
  if c.system_id is null or exists(select 1 from public.it_access where ticket_id = new.id) then return null; end if;
  d := coalesce(case when new.form->>'days' ~ '^\d{1,3}$' then (new.form->>'days')::int end, c.access_days);
  insert into public.it_access(company_id, employee_id, system_id, system, level, granted_on, granted_by, expires_on, ticket_id)
  values (new.company_id, new.employee_id, c.system_id, '-', left(coalesce(nullif(new.form->>'level', ''), c.level), 80), public.riyadh_today(), left(coalesce(new.assignee_name, 'تقنية المعلومات'), 120),
          case when d between 1 and 365 then public.riyadh_today() + d end, new.id);
  return null;
end $$;
drop trigger if exists it_grant_trg on public.it_tickets;
create trigger it_grant_trg after update of status on public.it_tickets for each row execute function public.it_grant_trg();

-- Waad's own users as an access list (role, extra roles, permissions, branches), limited to the reader's branches
create or replace function public.it_waad_access(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'employee_id', m.employee_id, 'name', coalesce(e.full_name, split_part(u.email, '@', 1)),
      'role', m.role, 'extra_roles', coalesce(m.extra_roles, '{}'), 'perms', coalesce((select array_agg(p.perm order by p.perm) from public.member_perms p where p.company_id = m.company_id and p.user_id = m.user_id), '{}'),
      'branches', coalesce(m.branches, case when m.branch_id is not null then array[m.branch_id] end), 'left', e.end_date is not null and e.end_date < public.riyadh_today()) order by m.role, e.full_name)
    from public.members m join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id
   where m.company_id = p_company and (p_company in (select public.unscoped_cos()) or m.employee_id is null or public.emp_branch_ok(p_company, m.employee_id))), '[]');
end $$;
-- every access a person holds: the systems register + Waad (each role and permission is a level of the «وعد» system)
create or replace function public.it_access_all(p_company uuid) returns table(employee_id uuid, system_id uuid, system text, level text, access_id uuid, source text)
language sql stable security definer set search_path = public as $$
  select a.employee_id, a.system_id, a.system, coalesce(a.level, ''), a.id, 'it' from public.it_access a where a.company_id = p_company and a.revoked_on is null
  union all
  select m.employee_id, w.id, w.name, l.lv, null::uuid, 'waad' from public.members m
    cross join lateral (select m.role lv union select unnest(coalesce(m.extra_roles, '{}')) union select p.perm from public.member_perms p where p.company_id = m.company_id and p.user_id = m.user_id) l
    left join public.it_systems w on w.company_id = m.company_id and w.is_waad
   where m.company_id = p_company and m.employee_id is not null
$$;
-- the «وعد» system row (made once, its levels = the roles and the permissions)
create or replace function public.it_waad_system(p_company uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare sid uuid;
begin
  perform public.it_need(p_company);
  select id into sid from public.it_systems where company_id = p_company and is_waad;
  if found then return sid; end if;
  insert into public.it_systems(company_id, name, is_waad, levels, privileged, owner_emp, description)
  values (p_company, 'وعد', true, array['owner','admin','hr','finance','accountant','storekeeper','sales','purch','employee'], array['owner','admin'],
          (select employee_id from public.members where company_id = p_company and role = 'owner' limit 1), 'نظام وعد نفسه: الأدوار والصلاحيات')
  on conflict (company_id, name) do update set is_waad = true returning id into sid;
  return sid;
end $$;

-- segregation of duties: two accesses one person must not hold together
create table if not exists public.it_sod_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 200),
  a_system uuid not null references public.it_systems(id) on delete cascade, a_level text check (length(a_level) <= 80),
  b_system uuid not null references public.it_systems(id) on delete cascade, b_level text check (length(b_level) <= 80),
  note text check (length(note) <= 500),
  created_at timestamptz not null default now()
);
create index if not exists it_sod_co on public.it_sod_rules(company_id);
create index if not exists it_sod_a on public.it_sod_rules(a_system);
create index if not exists it_sod_b on public.it_sod_rules(b_system);
create or replace function public.it_sod_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(distinct s.id) from public.it_systems s where s.id in (new.a_system, new.b_system) and s.company_id = new.company_id) <> (case when new.a_system = new.b_system then 1 else 2 end) then
    raise exception 'النظام ليس في منشأتك'; end if;
  if new.a_system = new.b_system and new.a_level is not distinct from new.b_level then raise exception 'اختر صلاحيتين مختلفتين'; end if;
  return new;
end $$;
drop trigger if exists it_sod_guard on public.it_sod_rules;
create trigger it_sod_guard before insert or update on public.it_sod_rules for each row execute function public.it_sod_guard();
create or replace function public.it_sod_conflicts(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('rule', r.title, 'employee', e.id, 'name', e.full_name, 'a', x.system || coalesce(' · ' || nullif(x.level, ''), ''), 'b', y.system || coalesce(' · ' || nullif(y.level, ''), '')) order by e.full_name)
    from public.it_sod_rules r
    join lateral (select * from public.it_access_all(p_company)) x on x.system_id = r.a_system and (r.a_level is null or x.level = r.a_level)
    join lateral (select * from public.it_access_all(p_company)) y on y.system_id = r.b_system and (r.b_level is null or y.level = r.b_level) and y.employee_id = x.employee_id
         and (x.system_id <> y.system_id or x.level <> y.level)
    join public.employees e on e.id = x.employee_id
   where r.company_id = p_company and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))), '[]');
end $$;
-- before approving an access request: would it clash with what the person already holds
create or replace function public.it_sod_check(p_ticket uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t public.it_tickets; c public.it_catalog; lv text;
begin
  select * into t from public.it_tickets where id = p_ticket;
  if not found or not (t.approver_user = (select auth.uid()) or t.company_id in (select public.it_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into c from public.it_catalog where id = t.catalog_id;
  if c.system_id is null or t.employee_id is null then return '[]'; end if;
  lv := coalesce(nullif(t.form->>'level', ''), c.level);
  return coalesce((select jsonb_agg(distinct r.title) from public.it_sod_rules r join public.it_access_all(t.company_id) h on h.employee_id = t.employee_id
     where r.company_id = t.company_id and ((r.a_system = c.system_id and (r.a_level is null or r.a_level = lv) and h.system_id = r.b_system and (r.b_level is null or h.level = r.b_level))
                                         or (r.b_system = c.system_id and (r.b_level is null or r.b_level = lv) and h.system_id = r.a_system and (r.a_level is null or h.level = r.a_level)))), '[]');
end $$;

-- review campaigns: every live access (Waad's own users included) goes to the person's manager to keep or remove
create table if not exists public.it_reviews (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  due_on date not null,
  status text not null default 'open' check (status in ('open','closed')),
  include_waad boolean not null default true,
  systems uuid[],
  by_name text, created_at timestamptz not null default now(), closed_at timestamptz,
  unique (company_id, no)
);
create index if not exists it_reviews_co on public.it_reviews(company_id, status);
create table if not exists public.it_review_items (
  id uuid primary key default gen_random_uuid(),
  review_id uuid not null references public.it_reviews(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete cascade,
  person text, system_id uuid references public.it_systems(id) on delete set null, system text not null, level text,
  access_id uuid references public.it_access(id) on delete set null, member_user uuid references auth.users(id) on delete set null,
  source text not null check (source in ('it','waad')), privileged boolean not null default false,
  reviewer_user uuid references auth.users(id) on delete set null, reviewer_name text,
  decision text check (decision in ('keep','revoke')), note text check (length(note) <= 500), decided_at timestamptz, decided_by text,
  ticket_id uuid references public.it_tickets(id) on delete set null
);
create index if not exists it_review_items_r on public.it_review_items(review_id);
create index if not exists it_review_items_co on public.it_review_items(company_id);
create index if not exists it_review_items_u on public.it_review_items(reviewer_user) where decision is null;
create index if not exists it_review_items_emp on public.it_review_items(employee_id);
create index if not exists it_review_items_sys on public.it_review_items(system_id);
create index if not exists it_review_items_acc on public.it_review_items(access_id);
create index if not exists it_review_items_mu on public.it_review_items(member_user);
create index if not exists it_review_items_t on public.it_review_items(ticket_id);

create or replace function public.it_review_start(p_company uuid, p_title text, p_due date, p_systems uuid[] default null, p_waad boolean default true) returns jsonb
language plpgsql security definer set search_path = public as $$
declare rid uuid; n int := 0; r record; rv uuid; me uuid := (select auth.uid()); ws uuid;
begin
  perform public.it_need(p_company);
  if p_due is null or p_due < public.riyadh_today() then raise exception 'اختر موعدا لانتهاء المراجعة'; end if;
  if p_waad then ws := public.it_waad_system(p_company); end if;
  insert into public.it_reviews(company_id, no, title, due_on, include_waad, systems, by_name)
  values (p_company, public.next_doc_no(p_company, 'ARC'), btrim(p_title), p_due, coalesce(p_waad, true), nullif(p_systems, '{}'), public.signer_name(p_company)) returning id into rid;
  for r in select a.id, a.employee_id, a.system_id, a.system, a.level, a.privileged, e.full_name, e.manager_id, s.owner_emp
             from public.it_access a join public.employees e on e.id = a.employee_id left join public.it_systems s on s.id = a.system_id
            where a.company_id = p_company and a.revoked_on is null and (p_systems is null or cardinality(p_systems) = 0 or a.system_id = any(p_systems)) loop
    rv := coalesce(public.it_emp_user(p_company, r.manager_id), public.it_emp_user(p_company, r.owner_emp), public.it_owner(p_company));
    if rv = public.it_emp_user(p_company, r.employee_id) then rv := public.it_owner(p_company); end if;
    insert into public.it_review_items(review_id, company_id, employee_id, person, system_id, system, level, access_id, source, privileged, reviewer_user, reviewer_name)
    values (rid, p_company, r.employee_id, r.full_name, r.system_id, r.system, r.level, r.id, 'it', r.privileged, rv, public.it_user_name(p_company, rv));
    n := n + 1;
  end loop;
  if p_waad then
    for r in select m.user_id, m.employee_id, m.role, coalesce(e.full_name, split_part(u.email, '@', 1)) nm, e.manager_id,
                    concat_ws(' · ', m.role, nullif(array_to_string(coalesce(m.extra_roles, '{}'), '، '), ''), (select string_agg(p.perm, '، ' order by p.perm) from public.member_perms p where p.company_id = m.company_id and p.user_id = m.user_id)) lv
               from public.members m join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id
              where m.company_id = p_company and m.role <> 'owner' loop
      rv := coalesce(public.it_emp_user(p_company, r.manager_id), public.it_owner(p_company));
      if rv = r.user_id then rv := public.it_owner(p_company); end if;
      insert into public.it_review_items(review_id, company_id, employee_id, person, system_id, system, level, member_user, source, privileged, reviewer_user, reviewer_name)
      values (rid, p_company, r.employee_id, r.nm, ws, 'وعد', left(r.lv, 300), r.user_id, 'waad', r.role in ('admin'), rv, public.it_user_name(p_company, rv));
      n := n + 1;
    end loop;
  end if;
  return jsonb_build_object('id', rid, 'items', n);
end $$;
-- the reviewer decides: keep (the access is confirmed reviewed) or remove (the access is closed; for Waad a ticket asks the owner/admin
-- to remove it on the users page, Waad users are never changed from here)
create or replace function public.it_review_decide(p_item uuid, p_keep boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare i public.it_review_items; rv public.it_reviews; who text; tid uuid; pr text;
begin
  select * into i from public.it_review_items where id = p_item for update;
  if not found then raise exception 'غير موجود'; end if;
  select * into rv from public.it_reviews where id = i.review_id;
  if not (i.reviewer_user = (select auth.uid()) or public.has_role(i.company_id, array['owner'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if rv.status <> 'open' then raise exception 'المراجعة مغلقة'; end if;
  if i.decision is not null then raise exception 'سجّلت قرارك من قبل'; end if;
  if not p_keep and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب سحب الصلاحية'; end if;
  who := public.signer_name(i.company_id);
  if i.source = 'it' and i.access_id is not null then
    if p_keep then update public.it_access set reviewed_on = public.riyadh_today(), reviewed_by = left(who, 120) where id = i.access_id;
    else update public.it_access set revoked_on = public.riyadh_today(), revoked_by = left(who, 120), revoke_reason = left('مراجعة ' || rv.no || ': ' || btrim(p_note), 500) where id = i.access_id and revoked_on is null; end if;
  elsif i.source = 'waad' and not p_keep then
    pr := public.it_priority(public.it_matrix(i.company_id), 'low', 'high');
    insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, impact, urgency, priority, subject, body, source, due_at)
    values (i.company_id, public.next_doc_no(i.company_id, 'IT'), (select auth.uid()), who, i.employee_id, 'access', 'low', 'high', pr,
            left('سحب صلاحية في وعد: ' || coalesce(i.person, ''), 200), left('مراجعة الصلاحيات ' || rv.no || E'\nالصلاحية: ' || coalesce(i.level, '') || E'\nالسبب: ' || btrim(p_note)
            || E'\nيعدّلها المالك أو مدير النظام من صفحة المستخدمين.', 4000), 'system', now() + make_interval(secs => public.it_target_h(i.company_id, 'res', pr) * 3600))
    returning id into tid;
  end if;
  update public.it_review_items set decision = case when p_keep then 'keep' else 'revoke' end, note = nullif(left(btrim(coalesce(p_note, '')), 500), ''), decided_at = now(), decided_by = who, ticket_id = tid where id = p_item;
end $$;
create or replace function public.it_review_close(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare rv public.it_reviews;
begin
  select * into rv from public.it_reviews where id = p_id for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(rv.company_id);
  update public.it_reviews set status = 'closed', closed_at = now() where id = p_id and status = 'open';
  return (select jsonb_build_object('items', count(*), 'kept', count(*) filter (where decision = 'keep'), 'revoked', count(*) filter (where decision = 'revoke'),
                 'undecided', count(*) filter (where decision is null)) from public.it_review_items where review_id = p_id);
end $$;

/* ===================== 13. security incidents ===================== */
create table if not exists public.it_sec_incidents (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  kind text not null default 'other' check (kind in ('phishing','malware','ransomware','data_breach','unauthorized','dos','lost_device','insider','other')),
  severity text not null default 'medium' check (severity in ('low','medium','high','critical')),
  status text not null default 'reported' check (status in ('reported','triage','contained','eradicated','recovered','closed','false_positive')),
  detected_at timestamptz not null default now(),
  reported_by uuid, reporter_name text,
  description text check (length(description) <= 4000), affected text check (length(affected) <= 2000),
  personal_data boolean not null default false, records_affected int check (records_affected is null or records_affected >= 0),
  lead_user uuid references auth.users(id) on delete set null, lead_name text,
  asset_id uuid references public.it_assets(id) on delete set null, ci_id uuid references public.it_cis(id) on delete set null,
  contained_at timestamptz, eradicated_at timestamptz, recovered_at timestamptz, closed_at timestamptz,
  lessons text check (length(lessons) <= 4000),
  authority_at timestamptz, authority_ref text check (length(authority_ref) <= 120), subjects_at timestamptz,
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists it_sec_co on public.it_sec_incidents(company_id, status);
create index if not exists it_sec_lead on public.it_sec_incidents(lead_user);
create index if not exists it_sec_asset on public.it_sec_incidents(asset_id);
create index if not exists it_sec_ci on public.it_sec_incidents(ci_id);
create index if not exists it_sec_rep on public.it_sec_incidents(reported_by);
create table if not exists public.it_sec_events (
  id uuid primary key default gen_random_uuid(),
  incident_id uuid not null references public.it_sec_incidents(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  step text not null, body text check (length(body) <= 2000), by_name text, at timestamptz not null default now()
);
create index if not exists it_sec_events_i on public.it_sec_events(incident_id, at);
create index if not exists it_sec_events_co on public.it_sec_events(company_id);
-- the number, and the steps' times only through it_sec_step (so the timeline cannot be rewritten)
create or replace function public.it_sec_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.no := public.next_doc_no(new.company_id, 'SEC'); new.reported_by := coalesce(new.reported_by, (select auth.uid())); new.reporter_name := coalesce(new.reporter_name, public.signer_name(new.company_id));
    if coalesce(current_setting('waad.it_sec', true), '') <> '1' then new.status := 'reported'; new.contained_at := null; new.eradicated_at := null; new.recovered_at := null; new.closed_at := null; new.authority_at := null; new.subjects_at := null; end if;
  elsif coalesce(current_setting('waad.it_sec', true), '') <> '1' then
    new.no := old.no; new.status := old.status; new.contained_at := old.contained_at; new.eradicated_at := old.eradicated_at; new.recovered_at := old.recovered_at;
    new.closed_at := old.closed_at; new.authority_at := old.authority_at; new.subjects_at := old.subjects_at; new.reported_by := old.reported_by; new.detected_at := old.detected_at;
  end if;
  if new.asset_id is not null and not exists(select 1 from public.it_assets a where a.id = new.asset_id and a.company_id = new.company_id) then raise exception 'الجهاز ليس في منشأتك'; end if;
  if new.ci_id is not null and not exists(select 1 from public.it_cis a where a.id = new.ci_id and a.company_id = new.company_id) then raise exception 'العنصر ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists it_sec_trg on public.it_sec_incidents;
create trigger it_sec_trg before insert or update on public.it_sec_incidents for each row execute function public.it_sec_trg();
-- any employee reports (a suspicious e-mail, a lost phone…); only the IT team sees the register
create or replace function public.it_sec_report(p_company uuid, p_kind text, p_title text, p_body text) returns text
language plpgsql security definer set search_path = public as $$
declare n text;
begin
  if not public.is_member(p_company) or not public.tier_ok(p_company, 'numow') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_kind, '') not in ('phishing','malware','ransomware','data_breach','unauthorized','dos','lost_device','insider','other') then raise exception 'اختر نوع الحادث'; end if;
  if (select count(*) from public.it_sec_incidents where company_id = p_company and reported_by = (select auth.uid()) and created_at > now() - interval '1 hour') >= 10 then raise exception 'بلاغات كثيرة، حاول لاحقا'; end if;
  insert into public.it_sec_incidents(company_id, no, title, kind, description, severity) values (p_company, '-', btrim(p_title), p_kind, nullif(left(btrim(coalesce(p_body, '')), 4000), ''),
    case when p_kind in ('ransomware','data_breach') then 'high' else 'medium' end) returning no into n;
  return n;
end $$;
create or replace function public.it_sec_mine(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('no', s.no, 'title', s.title, 'kind', s.kind, 'status', s.status, 'at', s.created_at) order by s.created_at desc)
    from public.it_sec_incidents s where s.company_id = p_company and s.reported_by = (select auth.uid())), '[]');
end $$;
-- the response steps: triage → contained → eradicated → recovered → closed (lessons learned required), authority / people notified
create or replace function public.it_sec_step(p_id uuid, p_step text, p_note text default null, p_ref text default null) returns void
language plpgsql security definer set search_path = public as $$
declare s public.it_sec_incidents;
begin
  select * into s from public.it_sec_incidents where id = p_id for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(s.company_id);
  if s.status in ('closed','false_positive') and p_step not in ('note') then raise exception 'الحادث مغلق'; end if;
  if p_step not in ('triage','contained','eradicated','recovered','closed','false_positive','authority','subjects','note','lead') then raise exception 'خطوة غير معروفة'; end if;
  if p_step = 'closed' and length(btrim(coalesce(s.lessons, ''))) < 3 then raise exception 'اكتب الدروس المستفادة قبل الإغلاق'; end if;
  if p_step = 'closed' and s.contained_at is null then raise exception 'سجّل الاحتواء أولا'; end if;
  if p_step in ('note','false_positive') and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب الملاحظة'; end if;
  perform set_config('waad.it_sec', '1', true);
  update public.it_sec_incidents set
    status = case when p_step in ('triage','contained','eradicated','recovered','closed','false_positive') then p_step else status end,
    contained_at = case when p_step = 'contained' then coalesce(contained_at, now()) else contained_at end,
    eradicated_at = case when p_step = 'eradicated' then coalesce(eradicated_at, now()) else eradicated_at end,
    recovered_at = case when p_step = 'recovered' then coalesce(recovered_at, now()) else recovered_at end,
    closed_at = case when p_step in ('closed','false_positive') then now() else closed_at end,
    authority_at = case when p_step = 'authority' then now() else authority_at end,
    authority_ref = case when p_step = 'authority' then nullif(left(btrim(coalesce(p_ref, '')), 120), '') else authority_ref end,
    subjects_at = case when p_step = 'subjects' then now() else subjects_at end,
    lead_user = case when p_step = 'lead' then (select auth.uid()) else lead_user end,
    lead_name = case when p_step = 'lead' then public.signer_name(s.company_id) else lead_name end
   where id = p_id;
  perform set_config('waad.it_sec', '', true);
  insert into public.it_sec_events(incident_id, company_id, step, body, by_name) values (p_id, s.company_id, p_step, nullif(left(btrim(coalesce(p_note, '')), 2000), ''), public.signer_name(s.company_id));
end $$;

/* ===================== 14. vulnerabilities and patching ===================== */
create table if not exists public.it_vulns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  ref text check (length(ref) <= 60),
  title text not null check (length(btrim(title)) between 2 and 300),
  source text check (length(source) <= 80),
  severity text not null default 'medium' check (severity in ('critical','high','medium','low','info')),
  cvss numeric(3,1) check (cvss is null or cvss between 0 and 10),
  asset_id uuid references public.it_assets(id) on delete set null,
  ci_id uuid references public.it_cis(id) on delete set null,
  host text check (length(host) <= 200),
  found_on date not null default current_date, last_seen_on date, due_on date,
  status text not null default 'open' check (status in ('open','in_progress','fixed','accepted','false_positive')),
  change_id uuid references public.it_changes(id) on delete set null,
  fixed_on date, accept_reason text check (length(accept_reason) <= 1000), accept_until date,
  notes text check (length(notes) <= 1000),
  created_at timestamptz not null default now()
);
create index if not exists it_vulns_co on public.it_vulns(company_id, status);
create index if not exists it_vulns_asset on public.it_vulns(asset_id);
create index if not exists it_vulns_ci on public.it_vulns(ci_id);
create index if not exists it_vulns_change on public.it_vulns(change_id);
-- the deadline from the severity (the company's days), fixed date, accepted risk only by the owner or admin with a reason and an end
create or replace function public.it_vuln_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare dd int;
begin
  if new.asset_id is not null and not exists(select 1 from public.it_assets a where a.id = new.asset_id and a.company_id = new.company_id) then raise exception 'الجهاز ليس في منشأتك'; end if;
  if new.ci_id is not null and not exists(select 1 from public.it_cis a where a.id = new.ci_id and a.company_id = new.company_id) then raise exception 'العنصر ليس في منشأتك'; end if;
  if new.change_id is not null and not exists(select 1 from public.it_changes a where a.id = new.change_id and a.company_id = new.company_id) then raise exception 'التغيير ليس في منشأتك'; end if;
  if new.due_on is null or (tg_op = 'UPDATE' and new.severity <> old.severity and new.due_on = old.due_on) then
    dd := coalesce(((select vuln_days from public.it_settings where company_id = new.company_id) ->> new.severity)::int,
                   ('{"critical":15,"high":30,"medium":90,"low":180,"info":365}'::jsonb ->> new.severity)::int);
    new.due_on := new.found_on + dd;
  end if;
  if new.status = 'fixed' and (tg_op = 'INSERT' or old.status <> 'fixed') then new.fixed_on := coalesce(new.fixed_on, public.riyadh_today()); end if;
  if new.status <> 'fixed' then new.fixed_on := null; end if;
  if new.status = 'accepted' and (tg_op = 'INSERT' or old.status <> 'accepted') then
    if not public.has_role(new.company_id, array['owner','admin']) then raise exception 'قبول الخطر للمالك أو مدير النظام'; end if;
    if length(btrim(coalesce(new.accept_reason, ''))) < 3 or new.accept_until is null or new.accept_until > public.riyadh_today() + 366 then raise exception 'اكتب سبب قبول الخطر وتاريخ مراجعته خلال سنة'; end if;
  end if;
  return new;
end $$;
drop trigger if exists it_vuln_trg on public.it_vulns;
create trigger it_vuln_trg before insert or update on public.it_vulns for each row execute function public.it_vuln_trg();
-- a scan report (CSV from the customer's scanner): ref, title, severity, cvss, host / tag; seen again → last seen updated
create or replace function public.it_vulns_import(p_company uuid, p_source text, p_rows jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; aid uuid; sev text; n int := 0; upd int := 0; vid uuid; td date := public.riyadh_today();
begin
  perform public.it_need(p_company);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 20000 then raise exception 'حتى 20000 سطر'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    continue when length(btrim(coalesce(r->>'title', r->>'ref', ''))) < 2;
    aid := public.it_asset_match(p_company, r);
    sev := lower(btrim(coalesce(r->>'severity', '')));
    sev := case when sev in ('critical','high','medium','low','info') then sev when sev in ('حرجة','حرج') then 'critical' when sev in ('عالية','عالي') then 'high'
                when sev in ('متوسطة','متوسط','moderate') then 'medium' when sev in ('منخفضة','منخفض') then 'low'
                when r->>'cvss' ~ '^\d+(\.\d+)?$' then case when (r->>'cvss')::numeric >= 9 then 'critical' when (r->>'cvss')::numeric >= 7 then 'high' when (r->>'cvss')::numeric >= 4 then 'medium' when (r->>'cvss')::numeric > 0 then 'low' else 'info' end
                else 'medium' end;
    select id into vid from public.it_vulns v where v.company_id = p_company and v.status in ('open','in_progress','accepted')
       and coalesce(v.ref, v.title) = left(btrim(coalesce(nullif(r->>'ref', ''), r->>'title')), 300)
       and (v.asset_id is not distinct from aid) and (aid is not null or v.host is not distinct from nullif(left(btrim(coalesce(r->>'host', r->>'hostname', '')), 200), '')) limit 1;
    if vid is not null then update public.it_vulns set last_seen_on = td where id = vid; upd := upd + 1; continue; end if;
    insert into public.it_vulns(company_id, ref, title, source, severity, cvss, asset_id, host, found_on, last_seen_on)
    values (p_company, nullif(left(btrim(coalesce(r->>'ref', '')), 60), ''), left(btrim(coalesce(nullif(r->>'title', ''), r->>'ref')), 300), nullif(left(btrim(coalesce(p_source, '')), 80), ''), sev,
            case when r->>'cvss' ~ '^\d+(\.\d+)?$' and (r->>'cvss')::numeric <= 10 then (r->>'cvss')::numeric end, aid, nullif(left(btrim(coalesce(r->>'host', r->>'hostname', '')), 200), ''), td, td);
    n := n + 1;
  end loop;
  return jsonb_build_object('new', n, 'seen_again', upd);
end $$;

/* ===================== 15. controls register (NCA ECC or any framework the company enters / imports) ===================== */
create table if not exists public.it_frameworks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (length(btrim(code)) between 1 and 40),
  name text not null check (length(btrim(name)) between 2 and 200),
  version text check (length(version) <= 40),
  source_note text check (length(source_note) <= 500),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, code)
);
create table if not exists public.it_controls (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  framework_id uuid not null references public.it_frameworks(id) on delete cascade,
  code text not null check (length(btrim(code)) between 1 and 40),
  domain text check (length(domain) <= 200), subdomain text check (length(subdomain) <= 200),
  title text check (length(title) <= 300), body text check (length(body) <= 4000),
  applicable boolean not null default true,
  status text not null default 'not_assessed' check (status in ('not_assessed','implemented','partial','not_implemented','not_applicable')),
  owner_emp uuid references public.employees(id) on delete set null,
  evidence text check (length(evidence) <= 2000), plan text check (length(plan) <= 2000), plan_due date,
  assessed_on date, assessed_by text, next_review date,
  created_at timestamptz not null default now(),
  unique (framework_id, code)
);
create index if not exists it_frameworks_co on public.it_frameworks(company_id);
create index if not exists it_controls_co on public.it_controls(company_id);
create index if not exists it_controls_owner on public.it_controls(owner_emp);
create or replace function public.it_controls_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.it_frameworks f where f.id = new.framework_id and f.company_id = new.company_id) then raise exception 'الإطار ليس في منشأتك'; end if;
  if new.owner_emp is not null and not exists(select 1 from public.employees e where e.id = new.owner_emp and e.company_id = new.company_id) then raise exception 'الموظف ليس في منشأتك'; end if;
  if tg_op = 'UPDATE' and new.status is distinct from old.status then new.assessed_on := public.riyadh_today(); new.assessed_by := left(public.signer_name(new.company_id), 120); end if;
  if new.status = 'not_applicable' then new.applicable := false; elsif not new.applicable then new.status := 'not_applicable'; end if;
  return new;
end $$;
drop trigger if exists it_controls_trg on public.it_controls;
create trigger it_controls_trg before insert or update on public.it_controls for each row execute function public.it_controls_trg();
create or replace function public.it_controls_import(p_framework uuid, p_rows jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare f public.it_frameworks; r jsonb; n int := 0; u int := 0;
begin
  select * into f from public.it_frameworks where id = p_framework;
  perform public.it_need(f.company_id);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 3000 then raise exception 'حتى 3000 ضابط'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    continue when length(btrim(coalesce(r->>'code', ''))) = 0;
    insert into public.it_controls(company_id, framework_id, code, domain, subdomain, title, body)
    values (f.company_id, p_framework, left(btrim(r->>'code'), 40), nullif(left(btrim(coalesce(r->>'domain', '')), 200), ''), nullif(left(btrim(coalesce(r->>'subdomain', '')), 200), ''),
            nullif(left(btrim(coalesce(r->>'title', '')), 300), ''), nullif(left(btrim(coalesce(r->>'body', '')), 4000), ''))
    on conflict (framework_id, code) do update set domain = coalesce(excluded.domain, it_controls.domain), subdomain = coalesce(excluded.subdomain, it_controls.subdomain),
       title = coalesce(excluded.title, it_controls.title), body = coalesce(excluded.body, it_controls.body);
    if (select xmax = 0 from public.it_controls where framework_id = p_framework and code = left(btrim(r->>'code'), 40)) then n := n + 1; else u := u + 1; end if;
  end loop;
  return jsonb_build_object('new', n, 'updated', u);
end $$;
-- the compliance score: implemented = 1, partial = ½, over the applicable controls; per domain; plans past their date
create or replace function public.it_compliance(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'code', f.code, 'name', f.name, 'version', f.version,
      'total', (select count(*) from public.it_controls c where c.framework_id = f.id),
      'applicable', (select count(*) from public.it_controls c where c.framework_id = f.id and c.applicable),
      'score', (select round(100 * sum(case c.status when 'implemented' then 1 when 'partial' then 0.5 else 0 end) / nullif(count(*), 0), 1) from public.it_controls c where c.framework_id = f.id and c.applicable),
      'by_status', (select coalesce(jsonb_object_agg(s, n), '{}') from (select c.status s, count(*) n from public.it_controls c where c.framework_id = f.id group by 1) z),
      'domains', (select coalesce(jsonb_agg(jsonb_build_object('domain', d, 'n', n, 'score', sc) order by d), '[]') from (
          select coalesce(c.domain, '—') d, count(*) n, round(100 * sum(case c.status when 'implemented' then 1 when 'partial' then 0.5 else 0 end) / nullif(count(*), 0), 1) sc
            from public.it_controls c where c.framework_id = f.id and c.applicable group by 1) z),
      'plans_late', (select count(*) from public.it_controls c where c.framework_id = f.id and c.applicable and c.status in ('partial','not_implemented') and c.plan_due < public.riyadh_today())) order by f.code)
    from public.it_frameworks f where f.company_id = p_company and f.active), '[]');
end $$;

/* ===================== 16. backup and disaster recovery of the company's own systems ===================== */
create table if not exists public.it_backups (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 200),
  ci_id uuid references public.it_cis(id) on delete set null,
  scope text check (length(scope) <= 500),
  method text not null default 'full' check (method in ('full','incremental','differential','snapshot','replication','export','other')),
  frequency text not null default 'daily' check (frequency in ('continuous','hourly','daily','weekly','monthly')),
  location text not null default 'offsite' check (location in ('onsite','offsite','cloud','offline')),
  retention_days int check (retention_days is null or retention_days between 1 and 36500),
  rpo_hours numeric(8,2) check (rpo_hours is null or rpo_hours >= 0), rto_hours numeric(8,2) check (rto_hours is null or rto_hours >= 0),
  encrypted boolean not null default false, offline_copy boolean not null default false,
  owner_emp uuid references public.employees(id) on delete set null,
  last_backup_on date, test_every_days int not null default 90 check (test_every_days between 7 and 730),
  last_test_on date, last_test_result text check (last_test_result in ('pass','partial','fail')), last_restore_hours numeric(8,2),
  dr_plan text check (length(dr_plan) <= 8000),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists it_backups_co on public.it_backups(company_id);
create index if not exists it_backups_ci on public.it_backups(ci_id);
create index if not exists it_backups_owner on public.it_backups(owner_emp);
create table if not exists public.it_backup_tests (
  id uuid primary key default gen_random_uuid(),
  backup_id uuid not null references public.it_backups(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  tested_on date not null, result text not null check (result in ('pass','partial','fail')),
  restore_hours numeric(8,2) check (restore_hours is null or restore_hours >= 0),
  note text check (length(note) <= 1000), by_name text, at timestamptz not null default now()
);
create index if not exists it_backup_tests_b on public.it_backup_tests(backup_id, tested_on desc);
create index if not exists it_backup_tests_co on public.it_backup_tests(company_id);
create or replace function public.it_backup_test(p_backup uuid, p_on date, p_result text, p_hours numeric, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare b public.it_backups;
begin
  select * into b from public.it_backups where id = p_backup for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(b.company_id);
  if coalesce(p_result, '') not in ('pass','partial','fail') then raise exception 'اختر نتيجة الاختبار'; end if;
  if p_on is null or p_on > public.riyadh_today() then raise exception 'تاريخ الاختبار لا يكون في المستقبل'; end if;
  if p_result <> 'pass' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ما الذي لم ينجح'; end if;
  insert into public.it_backup_tests(backup_id, company_id, tested_on, result, restore_hours, note, by_name)
  values (p_backup, b.company_id, p_on, p_result, case when p_hours >= 0 then round(p_hours, 2) end, nullif(left(btrim(coalesce(p_note, '')), 1000), ''), public.signer_name(b.company_id));
  update public.it_backups set last_test_on = p_on, last_test_result = p_result, last_restore_hours = case when p_hours >= 0 then round(p_hours, 2) end
   where id = p_backup and (last_test_on is null or last_test_on <= p_on);
end $$;

/* ===================== 17. IT vendors and their contracts; IT budget and cost per department ===================== */
create table if not exists public.it_vendors (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid references public.parties(id) on delete set null,
  name text not null check (length(btrim(name)) between 2 and 200),
  category text not null default 'services' check (category in ('hardware','software','cloud','telecom','services','security','other')),
  account_manager text check (length(account_manager) <= 120), support_email text check (length(support_email) <= 200), support_phone text check (length(support_phone) <= 40),
  sla_response_hours numeric(8,2), sla_resolution_hours numeric(8,2),
  notes text check (length(notes) <= 1000), active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create index if not exists it_vendors_co on public.it_vendors(company_id);
create index if not exists it_vendors_party on public.it_vendors(party_id);
alter table public.it_software drop constraint if exists it_software_vendor_fk;
alter table public.it_software add constraint it_software_vendor_fk foreign key (vendor_id) references public.it_vendors(id) on delete set null;
create table if not exists public.it_vendor_reviews (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid not null references public.it_vendors(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  period text not null check (length(btrim(period)) between 2 and 40),
  quality int not null check (quality between 1 and 5), delivery int not null check (delivery between 1 and 5), support int not null check (support between 1 and 5),
  note text check (length(note) <= 1000), by_name text, at timestamptz not null default now()
);
create index if not exists it_vendor_reviews_v on public.it_vendor_reviews(vendor_id);
create index if not exists it_vendor_reviews_co on public.it_vendor_reviews(company_id);
create or replace function public.it_vendor_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'it_vendors' then
    if new.party_id is not null and not exists(select 1 from public.parties p where p.id = new.party_id and p.company_id = new.company_id) then raise exception 'المورد ليس في منشأتك'; end if;
  else
    if not exists(select 1 from public.it_vendors v where v.id = new.vendor_id and v.company_id = new.company_id) then raise exception 'المورد ليس في منشأتك'; end if;
    new.by_name := public.signer_name(new.company_id); new.at := now();
  end if;
  return new;
end $$;
drop trigger if exists it_vendor_guard on public.it_vendors;
create trigger it_vendor_guard before insert or update on public.it_vendors for each row execute function public.it_vendor_guard();
drop trigger if exists it_vendor_guard on public.it_vendor_reviews;
create trigger it_vendor_guard before insert or update on public.it_vendor_reviews for each row execute function public.it_vendor_guard();
-- suppliers for the picker (IT does not read the parties table otherwise)
create or replace function public.it_supplier_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name) from public.parties p where p.company_id = p_company and p.kind = 'supplier' and p.active), '[]');
end $$;
-- each vendor: its purchase contracts (end, notice date, value), its software, bills this year, average rating
create or replace function public.it_vendor_overview(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare y int := extract(year from public.riyadh_today())::int;
begin
  perform public.it_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name, 'party', p.name, 'category', v.category,
      'contracts', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'no', a.no, 'title', a.title, 'end', a.end_date, 'notice', a.end_date - a.notice_days, 'auto_renew', a.auto_renew,
                     'value', a.value, 'status', a.status) order by a.end_date nulls last) from public.agreements a where a.company_id = p_company and a.party_id = v.party_id and a.direction <> 'sale'), '[]'),
      'software', (select count(*) from public.it_software s where s.vendor_id = v.id and s.active),
      'bills_year', coalesce((select sum(b.total) from public.purchase_bills b where b.company_id = p_company and b.party_id = v.party_id and extract(year from b.date) = y and b.status <> 'void'), 0),
      'rating', (select round(avg((r.quality + r.delivery + r.support) / 3.0), 1) from public.it_vendor_reviews r where r.vendor_id = v.id),
      'reviews', (select count(*) from public.it_vendor_reviews r where r.vendor_id = v.id)) order by v.name)
    from public.it_vendors v left join public.parties p on p.id = v.party_id where v.company_id = p_company), '[]');
end $$;

create table if not exists public.it_budgets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2000 and 2100),
  category text not null check (category in ('software','hardware','services','cloud','telecom','maintenance','staff','other')),
  amount numeric(14,2) not null check (amount >= 0),
  note text check (length(note) <= 500),
  unique (company_id, year, category)
);
create index if not exists it_budgets_co on public.it_budgets(company_id, year);
-- the year's IT money: budget per category vs what the registers plan (subscriptions, devices bought, maintenance, vendor contracts)
-- vs the IT vendors' bills in the books; cost shown back per department (licences per user + devices held, spread over the replacement years)
create or replace function public.it_spend(p_company uuid, p_year int) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare y0 date := make_date(p_year, 1, 1); y1 date := make_date(p_year, 12, 31); ry int := coalesce((select replace_years from public.it_settings where company_id = p_company), 4);
begin
  perform public.it_need(p_company);
  return jsonb_build_object(
    'budget', coalesce((select jsonb_object_agg(category, amount) from public.it_budgets where company_id = p_company and year = p_year), '{}'),
    'plan', jsonb_build_object(
      'software', coalesce((select sum(case s.billing when 'monthly' then s.cost * 12 when 'yearly' then s.cost else case when coalesce(s.renews_on, s.created_at::date) between y0 and y1 then s.cost else 0 end end)
                   from public.it_software s where s.company_id = p_company and s.active and s.kind not in ('cloud') and s.cost is not null), 0),
      'cloud', coalesce((select sum(case s.billing when 'monthly' then s.cost * 12 when 'yearly' then s.cost else 0 end) from public.it_software s where s.company_id = p_company and s.active and s.kind = 'cloud' and s.cost is not null), 0),
      'hardware', coalesce((select sum(a.cost) from public.it_assets a where a.company_id = p_company and a.purchased_on between y0 and y1), 0),
      'maintenance', coalesce((select sum(e.cost) from public.it_asset_events e where e.company_id = p_company and e.kind in ('maintenance','repair_in','repair_out') and e.at::date between y0 and y1), 0),
      'services', coalesce((select sum(a.value) from public.agreements a join public.it_vendors v on v.party_id = a.party_id and v.company_id = a.company_id
                   where a.company_id = p_company and a.direction <> 'sale' and a.start_date <= y1 and (a.end_date is null or a.end_date >= y0) and a.status <> 'cancelled'), 0)),
    'books', coalesce((select sum(b.total) from public.purchase_bills b where b.company_id = p_company and b.date between y0 and y1 and b.status <> 'void'
                   and b.party_id in (select party_id from public.it_vendors where company_id = p_company and party_id is not null)), 0),
    'employees', (select count(*) from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= y0) and e.hire_date <= y1),
    'by_dept', coalesce((select jsonb_agg(jsonb_build_object('dept', coalesce(d.name, '—'), 'people', z.people, 'software', round(z.sw, 2), 'hardware', round(z.hw, 2), 'total', round(z.sw + z.hw, 2)) order by z.sw + z.hw desc)
       from (select e.department_id dep, count(distinct e.id) people,
                    coalesce(sum((select sum(coalesce(s.unit_cost, case when coalesce(s.seats, 0) > 0 then case s.billing when 'monthly' then s.cost * 12 when 'yearly' then s.cost else 0 end / s.seats end, 0))
                                   from public.it_software_users u join public.it_software s on s.id = u.software_id and s.active where u.employee_id = e.id)), 0) sw,
                    coalesce(sum((select sum(coalesce(a.cost, 0) / ry) from public.it_assets a where a.employee_id = e.id and a.status = 'assigned')), 0) hw
               from public.employees e where e.company_id = p_company and e.end_date is null
                and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id)) group by e.department_id) z
       left join public.departments d on d.id = z.dep where z.sw + z.hw > 0), '[]'));
end $$;

/* ===================== 18. alerts, dashboard, history, housekeeping ===================== */
-- what needs the IT team's attention (the 0225 keys kept as they were; review_due now follows each system's own days)
create or replace function public.it_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); st public.it_settings;
begin
  if p_company not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into st from public.it_settings where company_id = p_company;
  return jsonb_build_object(
    'tickets_open', (select count(*) from public.it_tickets where company_id = p_company and status in ('open','in_progress','waiting')),
    'tickets_late', (select count(*) from public.it_tickets where company_id = p_company and status in ('open','in_progress','waiting') and due_at < now()),
    'response_late', (select count(*) from public.it_tickets where company_id = p_company and status = 'open' and first_response_at is null and response_due_at < now()),
    'unassigned', (select count(*) from public.it_tickets where company_id = p_company and status = 'open' and assignee is null),
    'renewals', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'renews_on', s.renews_on, 'cost', s.cost) order by s.renews_on)
        from public.it_software s where s.company_id = p_company and s.active and s.renews_on between td - 30 and td + 30), '[]'),
    'seats_over', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'seats', s.seats, 'used', u.n))
        from public.it_software s join (select software_id, count(*) n from public.it_software_users where company_id = p_company group by 1) u on u.software_id = s.id
       where s.company_id = p_company and s.active and s.seats is not null and u.n > s.seats), '[]'),
    'leavers_access', coalesce((select jsonb_agg(jsonb_build_object('access', a.id, 'employee', e.id, 'name', e.full_name, 'system', a.system, 'ended', e.end_date))
        from public.it_access a join public.employees e on e.id = a.employee_id
       where a.company_id = p_company and a.revoked_on is null and e.end_date is not null and e.end_date < td), '[]'),
    'leavers_assets', coalesce((select jsonb_agg(jsonb_build_object('asset', a.id, 'tag', a.tag, 'employee', e.id, 'name', e.full_name, 'ended', e.end_date))
        from public.it_assets a join public.employees e on e.id = a.employee_id
       where a.company_id = p_company and a.status = 'assigned' and e.end_date is not null and e.end_date < td), '[]'),
    'review_due', (select count(*) from public.it_access a left join public.it_systems s on s.id = a.system_id where a.company_id = p_company and a.revoked_on is null
        and coalesce(a.reviewed_on, a.granted_on) < td - case when a.privileged then coalesce(s.priv_review_days, 30) else coalesce(s.review_days, 90) end),
    'access_ending', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'name', e.full_name, 'system', a.system, 'until', a.expires_on) order by a.expires_on)
        from public.it_access a join public.employees e on e.id = a.employee_id where a.company_id = p_company and a.revoked_on is null and a.expires_on between td and td + 7), '[]'),
    'warranty', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'tag', a.tag, 'until', a.warranty_until) order by a.warranty_until)
        from public.it_assets a where a.company_id = p_company and a.status not in ('retired','disposed') and a.warranty_until between td and td + 30), '[]'),
    'certs', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'kind', c.kind, 'expires_on', c.expires_on) order by c.expires_on)
        from public.it_certs c where c.company_id = p_company and c.active and c.expires_on <= td + 30), '[]'),
    'contracts', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'title', a.title, 'vendor', v.name, 'notice', a.end_date - a.notice_days, 'end', a.end_date) order by a.end_date)
        from public.agreements a join public.it_vendors v on v.party_id = a.party_id and v.company_id = a.company_id
       where a.company_id = p_company and a.direction <> 'sale' and a.end_date is not null and a.end_date >= td and a.end_date - a.notice_days <= td + 30), '[]'),
    'backups', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'last_test', b.last_test_on, 'result', b.last_test_result) order by b.name)
        from public.it_backups b where b.company_id = p_company and b.active and (b.last_test_on is null or b.last_test_on < td - b.test_every_days or b.last_test_result = 'fail'
             or (b.rto_hours is not null and b.last_restore_hours > b.rto_hours))), '[]'),
    'vulns_late', (select count(*) from public.it_vulns v where v.company_id = p_company and v.status in ('open','in_progress') and v.due_on < td),
    'vulns_accept_end', (select count(*) from public.it_vulns v where v.company_id = p_company and v.status = 'accepted' and v.accept_until < td),
    'sec_open', (select count(*) from public.it_sec_incidents s where s.company_id = p_company and s.status not in ('closed','false_positive')),
    'sec_notify', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'no', s.no, 'title', s.title, 'due', s.detected_at + make_interval(hours => st.breach_hours)))
        from public.it_sec_incidents s where s.company_id = p_company and s.personal_data and s.authority_at is null and st.breach_hours is not null and s.status not in ('false_positive')), '[]'),
    'majors', (select count(*) from public.it_majors m where m.company_id = p_company and m.status not in ('resolved','closed')),
    'endpoints_bad', (select count(*) from public.it_assets a where a.company_id = p_company and a.kind in ('laptop','desktop','phone','tablet','server') and a.status in ('in_stock','assigned','repair')
        and (a.encrypted is false or a.av_ok is false or a.last_patch_on < td - coalesce(st.patch_days, 30))),
    'reviews_open', (select count(*) from public.it_review_items i join public.it_reviews r on r.id = i.review_id where i.company_id = p_company and r.status = 'open' and i.decision is null),
    'reviews_late', (select count(*) from public.it_review_items i join public.it_reviews r on r.id = i.review_id where i.company_id = p_company and r.status = 'open' and i.decision is null and r.due_on < td),
    'controls_late', (select count(*) from public.it_controls c where c.company_id = p_company and c.applicable and c.status in ('partial','not_implemented') and c.plan_due < td),
    'replace_due', (select count(*) from public.it_assets a where a.company_id = p_company and a.status in ('in_stock','assigned') and a.purchased_on < td - make_interval(years => coalesce(st.replace_years, 4))));
end $$;

-- the IT dashboard for a period
create or replace function public.it_dashboard(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); ry int := coalesce((select replace_years from public.it_settings where company_id = p_company), 4);
begin
  perform public.it_need(p_company);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1100 then raise exception 'اختر فترة صحيحة'; end if;
  return (with t as (select * from public.it_tickets x where x.company_id = p_company and x.created_at::date between p_from and p_to and x.status <> 'rejected'),
               tn as (select n.ticket_id, count(*) filter (where public.it_is_team(p_company, n.by_user) and n.by_user is distinct from t2.requester) team_notes
                        from public.it_ticket_notes n join t t2 on t2.id = n.ticket_id group by 1)
    select jsonb_build_object(
      'tickets', (select count(*) from t), 'resolved', (select count(*) from t where resolved_at is not null),
      'weekly', coalesce((select jsonb_agg(jsonb_build_object('week', w, 'n', n) order by w) from (select to_char(date_trunc('week', created_at), 'YYYY-MM-DD') w, count(*) n from t group by 1) z), '[]'),
      'by_category', coalesce((select jsonb_object_agg(category, n) from (select category, count(*) n from t group by 1) z), '{}'),
      'by_source', coalesce((select jsonb_object_agg(source, n) from (select source, count(*) n from t group by 1) z), '{}'),
      'by_priority', coalesce((select jsonb_object_agg(priority, n) from (select priority, count(*) n from t group by 1) z), '{}'),
      'avg_first_response_h', (select round(avg(extract(epoch from first_response_at - created_at) / 3600)::numeric, 1) from t where first_response_at is not null),
      'avg_resolve_h', (select round(avg((extract(epoch from resolved_at - created_at) - paused_secs) / 3600)::numeric, 1) from t where resolved_at is not null),
      'response_met', (select round(100.0 * count(*) filter (where first_response_at <= response_due_at) / nullif(count(*), 0), 1) from t where first_response_at is not null and response_due_at is not null),
      'resolve_met', (select round(100.0 * count(*) filter (where resolved_at <= due_at) / nullif(count(*), 0), 1) from t where resolved_at is not null),
      'fcr', (select round(100.0 * count(*) filter (where t.reopened = 0 and t.paused_secs = 0 and coalesce(tn.team_notes, 0) <= 1) / nullif(count(*), 0), 1) from t left join tn on tn.ticket_id = t.id where t.resolved_at is not null),
      'reopen_rate', (select round(100.0 * count(*) filter (where reopened > 0) / nullif(count(*), 0), 1) from t where resolved_at is not null),
      'csat', (select round(avg(csat)::numeric, 2) from t where csat is not null), 'csat_n', (select count(*) from t where csat is not null),
      'csat_by_category', coalesce((select jsonb_object_agg(category, a) from (select category, round(avg(csat)::numeric, 2) a from t where csat is not null group by 1) z), '{}'),
      'technicians', coalesce((select jsonb_agg(jsonb_build_object('user', a.assignee, 'name', a.nm, 'open', a.op, 'resolved', a.rs, 'avg_h', a.ah, 'csat', a.cs) order by a.rs desc) from (
          select x.assignee, max(x.assignee_name) nm,
                 (select count(*) from public.it_tickets o where o.company_id = p_company and o.assignee = x.assignee and o.status in ('open','in_progress','waiting')) op,
                 count(*) filter (where x.resolved_at is not null) rs, round(avg((extract(epoch from x.resolved_at - x.created_at) - x.paused_secs) / 3600)::numeric, 1) ah, round(avg(x.csat)::numeric, 2) cs
            from t x where x.assignee is not null group by x.assignee) a), '[]'),
      'top_assets', coalesce((select jsonb_agg(jsonb_build_object('tag', a.tag, 'kind', a.kind, 'n', z.n) order by z.n desc) from (select asset_id, count(*) n from t where asset_id is not null group by 1 order by 2 desc limit 10) z join public.it_assets a on a.id = z.asset_id), '[]'),
      'top_services', coalesce((select jsonb_agg(jsonb_build_object('name', c.name, 'n', z.n) order by z.n desc) from (select ci_id, count(*) n from t where ci_id is not null group by 1 order by 2 desc limit 10) z join public.it_cis c on c.id = z.ci_id), '[]'),
      'majors', (select count(*) from public.it_majors m where m.company_id = p_company and m.started_at::date between p_from and p_to),
      'changes', (select jsonb_build_object('done', count(*) filter (where status = 'done'), 'failed', count(*) filter (where status = 'failed'),
                    'success', round(100.0 * count(*) filter (where status = 'done') / nullif(count(*) filter (where status in ('done','failed')), 0), 1))
                  from public.it_changes c where c.company_id = p_company and c.created_at::date between p_from and p_to),
      'kb_solved', (select count(*) from public.it_kb_hits h where h.company_id = p_company and h.kind = 'solved' and h.at::date between p_from and p_to),
      'assets_age', (select jsonb_build_object('lt1', count(*) filter (where purchased_on > td - 365), 'y1_2', count(*) filter (where purchased_on <= td - 365 and purchased_on > td - 730),
                    'y2_3', count(*) filter (where purchased_on <= td - 730 and purchased_on > td - 1095), 'y3_plus', count(*) filter (where purchased_on <= td - 1095),
                    'unknown', count(*) filter (where purchased_on is null), 'replace_due', count(*) filter (where purchased_on < td - make_interval(years => ry)))
                  from public.it_assets a where a.company_id = p_company and a.status in ('in_stock','assigned','repair')),
      'assets_status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from public.it_assets where company_id = p_company group by 1) z), '{}'),
      'cost_year', coalesce((select sum(case s.billing when 'monthly' then s.cost * 12 when 'yearly' then s.cost else 0 end) from public.it_software s where s.company_id = p_company and s.active and s.cost is not null), 0)
                 + coalesce((select sum(a.cost) / ry from public.it_assets a where a.company_id = p_company and a.status in ('in_stock','assigned','repair') and a.cost is not null), 0),
      'employees', (select count(*) from public.employees e where e.company_id = p_company and e.end_date is null),
      'vulns', coalesce((select jsonb_object_agg(severity, n) from (select severity, count(*) n from public.it_vulns where company_id = p_company and status in ('open','in_progress') group by 1) z), '{}'),
      'sec_open', (select count(*) from public.it_sec_incidents s where s.company_id = p_company and s.status not in ('closed','false_positive'))));
end $$;

-- the change history of one IT record from the audit log (who changed what and when)
create or replace function public.it_history(p_company uuid, p_entity text, p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  if p_entity not in ('it_assets','it_access','it_software','it_software_users','it_systems','it_cis','it_controls','it_vulns','it_backups','it_certs','it_vendors','it_sec_incidents','it_kb','it_catalog','it_settings','it_team','it_groups','it_sod_rules','it_review_items','it_budgets') then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'action', l.action, 'by', coalesce(public.it_user_name(p_company, l.actor), '—'),
      'fields', case when l.action = 'update' then (select coalesce(jsonb_object_agg(k, jsonb_build_array(l.data->'old'->k, l.data->'new'->k)), '{}') from jsonb_object_keys(l.data->'new') k
                                                    where (l.data->'old'->k) is distinct from (l.data->'new'->k) and k not in ('updated_at')) end) order by l.at desc)
    from (select * from public.audit_log a where a.company_id = p_company and a.entity = p_entity and a.entity_id = p_id::text order by a.at desc limit 200) l), '[]');
end $$;

-- housekeeping run by the IT page and by the 10-minute job: escalations, temporary access that has ended
create or replace function public.it_housekeep_co(p_company uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare n int; x int;
begin
  n := public.it_escalate_co(p_company);
  update public.it_access set revoked_on = public.riyadh_today(), revoked_by = 'انتهاء المدة (تلقائي)', revoke_reason = 'وصول مؤقت انتهت مدته'
   where company_id = p_company and revoked_on is null and expires_on is not null and expires_on < public.riyadh_today();
  get diagnostics x = row_count;
  return jsonb_build_object('escalated', n, 'expired', x);
end $$;
create or replace function public.it_housekeep(p_company uuid) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  return public.it_housekeep_co(p_company);
end $$;
create or replace function public.it_jobs_run() returns jsonb language plpgsql security definer set search_path = public as $$
declare c uuid; e int := 0; x int := 0; r jsonb;
begin
  for c in select distinct company_id from public.it_tickets where status in ('open','in_progress') and esc_level < 2
           union select distinct company_id from public.it_access where revoked_on is null and expires_on < public.riyadh_today() loop
    r := public.it_housekeep_co(c); e := e + (r->>'escalated')::int; x := x + (r->>'expired')::int;
  end loop;
  return jsonb_build_object('escalated', e, 'expired', x);
end $$;
-- the bell for one person: pages, escalations to me, reviews waiting for me, the active notices
create or replace function public.it_my_alerts(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) or not public.tier_ok(p_company, 'numow') then return '{}'; end if;
  return jsonb_build_object(
    'pages', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'no', t.no, 'subject', t.subject, 'at', p.paged_at)) from public.it_pages p join public.it_tickets t on t.id = p.ticket_id
                       where p.company_id = p_company and p.user_id = (select auth.uid()) and p.acked_at is null), '[]'),
    'escalations', (select count(*) from public.it_escalations e where e.company_id = p_company and e.to_user = (select auth.uid()) and e.seen_at is null),
    'reviews', (select count(*) from public.it_review_items i join public.it_reviews r on r.id = i.review_id where i.company_id = p_company and i.reviewer_user = (select auth.uid()) and i.decision is null and r.status = 'open'),
    'rate', (select count(*) from public.it_tickets t where t.company_id = p_company and t.requester = (select auth.uid()) and t.status = 'resolved' and t.csat is null and t.resolved_at > now() - interval '14 days'),
    'majors', coalesce((select jsonb_agg(jsonb_build_object('no', m.no, 'title', m.title, 'status', m.status, 'at', m.started_at)) from public.it_majors m
                        where m.company_id = p_company and m.notify_all and m.status not in ('resolved','closed')), '[]'));
end $$;

/* ===================== 19. row security, grants, audit, function rights ===================== */
alter table public.it_groups enable row level security;
alter table public.it_group_members enable row level security;
alter table public.it_oncall enable row level security;
alter table public.it_pages enable row level security;
alter table public.it_escalations enable row level security;
alter table public.it_kb enable row level security;
alter table public.it_kb_hits enable row level security;
alter table public.it_files enable row level security;
alter table public.it_cis enable row level security;
alter table public.it_ci_rels enable row level security;
alter table public.it_majors enable row level security;
alter table public.it_major_updates enable row level security;
alter table public.it_freezes enable row level security;
alter table public.it_change_cis enable row level security;
alter table public.it_change_approvals enable row level security;
alter table public.it_asset_events enable row level security;
alter table public.it_audits enable row level security;
alter table public.it_audit_lines enable row level security;
alter table public.it_installs enable row level security;
alter table public.it_certs enable row level security;
alter table public.it_systems enable row level security;
alter table public.it_sod_rules enable row level security;
alter table public.it_reviews enable row level security;
alter table public.it_review_items enable row level security;
alter table public.it_sec_incidents enable row level security;
alter table public.it_sec_events enable row level security;
alter table public.it_vulns enable row level security;
alter table public.it_frameworks enable row level security;
alter table public.it_controls enable row level security;
alter table public.it_backups enable row level security;
alter table public.it_backup_tests enable row level security;
alter table public.it_vendors enable row level security;
alter table public.it_vendor_reviews enable row level security;
alter table public.it_budgets enable row level security;

-- the IT team keeps its registers (sets, never a function per row)
create policy it_groups_all on public.it_groups for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_group_members_all on public.it_group_members for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()) and group_id in (select g.id from public.it_groups g where g.company_id = it_group_members.company_id));
create policy it_oncall_all on public.it_oncall for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_oncall_mine on public.it_oncall for select using (user_id = (select auth.uid()));
create policy it_pages_read on public.it_pages for select using (company_id in (select public.it_cos()) or user_id = (select auth.uid()));
create policy it_escalations_read on public.it_escalations for select using (company_id in (select public.it_cos()) or to_user = (select auth.uid()));
create policy it_kb_team on public.it_kb for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_kb_read on public.it_kb for select using (company_id in (select public.my_cos()) and status = 'published' and audience = 'all');
create policy it_kb_hits_read on public.it_kb_hits for select using (company_id in (select public.it_cos()) or user_id = (select auth.uid()));
create policy it_files_read on public.it_files for select using (company_id in (select public.it_cos()) or ref_id in (select t.id from public.it_tickets t where t.requester = (select auth.uid())));
create policy it_files_add on public.it_files for insert with check (company_id in (select public.it_cos()) or ref_id in (select t.id from public.it_tickets t where t.requester = (select auth.uid())));
create policy it_files_del on public.it_files for delete using (company_id in (select public.it_cos()) or created_by = (select auth.uid()));
create policy it_cis_all on public.it_cis for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_ci_rels_all on public.it_ci_rels for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_majors_read on public.it_majors for select using (company_id in (select public.it_cos()));
create policy it_major_updates_read on public.it_major_updates for select using (company_id in (select public.it_cos()));
create policy it_freezes_all on public.it_freezes for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_change_cis_all on public.it_change_cis for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_change_approvals_read on public.it_change_approvals for select using (company_id in (select public.it_cos()));
create policy it_asset_events_read on public.it_asset_events for select using (company_id in (select public.it_cos()));
create policy it_audits_all on public.it_audits for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_audit_lines_read on public.it_audit_lines for select using (company_id in (select public.it_cos()));
create policy it_installs_all on public.it_installs for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_certs_all on public.it_certs for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_systems_all on public.it_systems for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_sod_all on public.it_sod_rules for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_reviews_read on public.it_reviews for select using (company_id in (select public.it_cos()) or id in (select i.review_id from public.it_review_items i where i.reviewer_user = (select auth.uid())));
create policy it_review_items_read on public.it_review_items for select using (company_id in (select public.it_cos()) or reviewer_user = (select auth.uid()));
create policy it_sec_all on public.it_sec_incidents for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_sec_events_read on public.it_sec_events for select using (company_id in (select public.it_cos()));
create policy it_vulns_all on public.it_vulns for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_frameworks_all on public.it_frameworks for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_controls_all on public.it_controls for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_backups_all on public.it_backups for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_backup_tests_read on public.it_backup_tests for select using (company_id in (select public.it_cos()));
create policy it_vendors_all on public.it_vendors for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_vendor_reviews_all on public.it_vendor_reviews for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_budgets_all on public.it_budgets for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));

grant select, insert, update, delete on public.it_groups, public.it_group_members, public.it_oncall, public.it_kb, public.it_cis, public.it_ci_rels, public.it_freezes, public.it_change_cis,
  public.it_audits, public.it_installs, public.it_certs, public.it_systems, public.it_sod_rules, public.it_vulns, public.it_frameworks, public.it_controls, public.it_backups,
  public.it_vendors, public.it_vendor_reviews, public.it_budgets to authenticated;
grant select, insert, update on public.it_sec_incidents to authenticated;
grant select, insert, delete on public.it_files to authenticated;
grant select on public.it_pages, public.it_escalations, public.it_kb_hits, public.it_majors, public.it_major_updates, public.it_change_approvals, public.it_asset_events, public.it_audit_lines,
  public.it_reviews, public.it_review_items, public.it_sec_events, public.it_backup_tests to authenticated;
revoke all on public.it_groups, public.it_group_members, public.it_oncall, public.it_pages, public.it_escalations, public.it_kb, public.it_kb_hits, public.it_files, public.it_cis, public.it_ci_rels,
  public.it_majors, public.it_major_updates, public.it_freezes, public.it_change_cis, public.it_change_approvals, public.it_asset_events, public.it_audits, public.it_audit_lines, public.it_installs,
  public.it_certs, public.it_systems, public.it_sod_rules, public.it_reviews, public.it_review_items, public.it_sec_incidents, public.it_sec_events, public.it_vulns, public.it_frameworks,
  public.it_controls, public.it_backups, public.it_backup_tests, public.it_vendors, public.it_vendor_reviews, public.it_budgets from anon;

-- every change to the IT registers is in the audit log (ECC / ISO 27001 reviewers ask who granted, removed or moved what)
do $do$
declare t text;
begin
  foreach t in array array['it_assets','it_access','it_software','it_software_users','it_team','it_settings','it_catalog','it_systems','it_sod_rules','it_cis','it_ci_rels','it_controls','it_vulns',
                           'it_backups','it_certs','it_vendors','it_budgets','it_groups','it_group_members','it_mailboxes','it_review_items','it_sec_incidents','it_kb','it_frameworks','it_oncall'] loop
    execute format('drop trigger if exists audit_%1$s on public.%1$I', t);
    execute format('create trigger audit_%1$s after insert or update or delete on public.%1$I for each row execute function public.audit_trigger()', t);
  end loop;
end $do$;

-- members' functions
revoke all on function public.it_priority(jsonb, text, text) from public, anon;
grant execute on function public.it_priority(jsonb, text, text) to authenticated;
revoke all on function public.it_ticket_new(uuid, text, text, text, text, text, uuid, uuid, uuid), public.it_ticket_triage(uuid, text, text, uuid, uuid, text), public.it_ticket_rate(uuid, int, text),
  public.it_ticket_reopen(uuid, text), public.it_page_ack(uuid), public.it_esc_seen(uuid), public.it_kb_search(uuid, text), public.it_kb_open(uuid), public.it_kb_feedback(uuid, text),
  public.it_kb_from(uuid, uuid), public.it_mailbox_set(uuid, text, text, text, text, boolean), public.it_mailbox_off(uuid), public.it_catalog_order(uuid, text, jsonb),
  public.it_ci_impact(uuid), public.it_major_declare(uuid, text, uuid, text, text, uuid[]), public.it_major_update(uuid, text, text), public.it_major_review(uuid, text, text, text),
  public.it_major_link(uuid, uuid), public.it_major_affected(uuid), public.it_status(uuid), public.it_change_check(uuid), public.it_change_pir(uuid, boolean, text),
  public.it_asset_assign(uuid, uuid, text, boolean), public.it_asset_return(uuid, boolean, text), public.it_asset_event(uuid, text, numeric, text), public.it_asset_dispose(uuid, text, text, text),
  public.it_po_list(uuid), public.it_assets_receive(uuid, uuid, jsonb), public.it_asset_capitalize(uuid, int, text), public.it_asset_link_fa(uuid, uuid), public.it_asset_book(uuid),
  public.it_asset_history(uuid), public.it_audit_scan(uuid, text), public.it_audit_close(uuid), public.it_audit_missing(uuid), public.it_installs_import(uuid, jsonb), public.it_usage_import(uuid, jsonb),
  public.it_sam_report(uuid), public.it_sam_reclaim(uuid, uuid[]), public.it_endpoints_import(uuid, jsonb), public.it_endpoint_report(uuid), public.it_waad_access(uuid), public.it_waad_system(uuid),
  public.it_sod_conflicts(uuid), public.it_sod_check(uuid), public.it_review_start(uuid, text, date, uuid[], boolean), public.it_review_decide(uuid, boolean, text), public.it_review_close(uuid),
  public.it_sec_report(uuid, text, text, text), public.it_sec_mine(uuid), public.it_sec_step(uuid, text, text, text), public.it_vulns_import(uuid, text, jsonb), public.it_controls_import(uuid, jsonb),
  public.it_compliance(uuid), public.it_backup_test(uuid, date, text, numeric, text), public.it_supplier_list(uuid), public.it_vendor_overview(uuid), public.it_spend(uuid, int),
  public.it_dashboard(uuid, date, date), public.it_history(uuid, text, uuid), public.it_housekeep(uuid), public.it_my_alerts(uuid) from public, anon;
grant execute on function public.it_ticket_new(uuid, text, text, text, text, text, uuid, uuid, uuid), public.it_ticket_triage(uuid, text, text, uuid, uuid, text), public.it_ticket_rate(uuid, int, text),
  public.it_ticket_reopen(uuid, text), public.it_page_ack(uuid), public.it_esc_seen(uuid), public.it_kb_search(uuid, text), public.it_kb_open(uuid), public.it_kb_feedback(uuid, text),
  public.it_kb_from(uuid, uuid), public.it_mailbox_set(uuid, text, text, text, text, boolean), public.it_mailbox_off(uuid), public.it_catalog_order(uuid, text, jsonb),
  public.it_ci_impact(uuid), public.it_major_declare(uuid, text, uuid, text, text, uuid[]), public.it_major_update(uuid, text, text), public.it_major_review(uuid, text, text, text),
  public.it_major_link(uuid, uuid), public.it_major_affected(uuid), public.it_status(uuid), public.it_change_check(uuid), public.it_change_pir(uuid, boolean, text),
  public.it_asset_assign(uuid, uuid, text, boolean), public.it_asset_return(uuid, boolean, text), public.it_asset_event(uuid, text, numeric, text), public.it_asset_dispose(uuid, text, text, text),
  public.it_po_list(uuid), public.it_assets_receive(uuid, uuid, jsonb), public.it_asset_capitalize(uuid, int, text), public.it_asset_link_fa(uuid, uuid), public.it_asset_book(uuid),
  public.it_asset_history(uuid), public.it_audit_scan(uuid, text), public.it_audit_close(uuid), public.it_audit_missing(uuid), public.it_installs_import(uuid, jsonb), public.it_usage_import(uuid, jsonb),
  public.it_sam_report(uuid), public.it_sam_reclaim(uuid, uuid[]), public.it_endpoints_import(uuid, jsonb), public.it_endpoint_report(uuid), public.it_waad_access(uuid), public.it_waad_system(uuid),
  public.it_sod_conflicts(uuid), public.it_sod_check(uuid), public.it_review_start(uuid, text, date, uuid[], boolean), public.it_review_decide(uuid, boolean, text), public.it_review_close(uuid),
  public.it_sec_report(uuid, text, text, text), public.it_sec_mine(uuid), public.it_sec_step(uuid, text, text, text), public.it_vulns_import(uuid, text, jsonb), public.it_controls_import(uuid, jsonb),
  public.it_compliance(uuid), public.it_backup_test(uuid, date, text, numeric, text), public.it_supplier_list(uuid), public.it_vendor_overview(uuid), public.it_spend(uuid, int),
  public.it_dashboard(uuid, date, date), public.it_history(uuid, text, uuid), public.it_housekeep(uuid), public.it_my_alerts(uuid) to authenticated;
-- inside the database only (triggers, jobs, helpers)
revoke all on function public.it_target_h(uuid, text, text), public.it_matrix(uuid), public.it_is_team(uuid, uuid), public.it_need(uuid), public.it_user_name(uuid, uuid), public.it_owner(uuid),
  public.it_emp_user(uuid, uuid), public.it_in_hours(uuid, timestamptz), public.it_oncall_now(uuid, uuid), public.it_route_trg(), public.it_sla_trg(), public.it_page_trg(), public.it_note_trg(),
  public.it_escalate_co(uuid), public.it_kb_trg(), public.it_files_guard(), public.it_mailboxes_due(), public.it_mailbox_result(uuid, text, int), public.it_mail_skip(uuid, text),
  public.it_mail_add(uuid, text, text, text, text, text), public.it_step_user(uuid, text, uuid, uuid, uuid), public.it_ci_guard(), public.it_change_cis_guard(), public.it_assets_guard(),
  public.it_kind_name(text, boolean), public.it_life_on(), public.it_life_off(), public.it_custody_trg(), public.it_sw_match(uuid, text), public.it_asset_match(uuid, jsonb),
  public.it_access_trg(), public.it_grant_trg(), public.it_access_all(uuid), public.it_sod_guard(), public.it_sec_trg(), public.it_vuln_trg(), public.it_controls_trg(), public.it_vendor_guard(),
  public.it_housekeep_co(uuid), public.it_jobs_run() from public, anon, authenticated;
-- 0225's functions keep their rights (re-created above with the same signatures)
revoke all on function public.it_ticket_open(uuid, text, text, text, text, uuid), public.it_ticket_update(uuid, text, uuid, text), public.it_request_decide(uuid, boolean, text),
  public.it_change_step(uuid, text, text), public.it_alerts(uuid) from public, anon;
grant execute on function public.it_ticket_open(uuid, text, text, text, text, uuid), public.it_ticket_update(uuid, text, uuid, text), public.it_request_decide(uuid, boolean, text),
  public.it_change_step(uuid, text, text), public.it_alerts(uuid) to authenticated;
notify pgrst, 'reload schema';
