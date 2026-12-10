-- 0232: IT, second stage (owner's request 2026-12-10, after comparing with ServiceNow ITSM and Odoo Helpdesk):
-- joiners and leavers from HR open IT tickets with checklists on their own (the leaver's ticket lists his system access and
-- devices, so nothing is left behind); a service catalog (request a laptop, access, software…) with the manager's or a role's
-- approval first; change management (normal / standard / emergency, risk, plan, rollback, approval by someone other than the
-- requester; standard changes are pre-approved); problems that group repeated tickets with root cause and workaround; and a
-- service-level report per priority (met / missed / average hours to resolve).

alter table public.it_tickets drop constraint if exists it_tickets_category_check;
alter table public.it_tickets add constraint it_tickets_category_check check (category in ('hardware','software','access','network','email','printer','other','onboarding','offboarding','request'));
alter table public.it_tickets drop constraint if exists it_tickets_status_check;
alter table public.it_tickets add constraint it_tickets_status_check check (status in ('pending_approval','rejected','open','in_progress','waiting','resolved','closed'));
alter table public.it_tickets add column if not exists catalog_id uuid;
alter table public.it_tickets add column if not exists problem_id uuid;
alter table public.it_tickets add column if not exists approver_user uuid;
alter table public.it_tickets add column if not exists approver_name text;
alter table public.it_tickets add column if not exists decided_at timestamptz;

create table if not exists public.it_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  auto_onboard boolean not null default false,
  auto_offboard boolean not null default false,
  onboard_tasks text[] not null default array['إنشاء البريد الإلكتروني','إنشاء حسابات الأنظمة حسب الوظيفة','تجهيز الجهاز وتسليمه','تعريف الموظف بسياسة استخدام الأجهزة'],
  offboard_tasks text[] not null default array['إيقاف البريد الإلكتروني وتحويله','نسخ ملفات العمل المهمة','إيقاف كل الحسابات'],
  updated_at timestamptz not null default now()
);
create table if not exists public.it_ticket_tasks (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.it_tickets(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 200),
  done boolean not null default false, done_by_name text, done_at timestamptz,
  sort int not null default 0
);
create table if not exists public.it_catalog (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  category text not null default 'request' check (category in ('hardware','software','access','network','email','printer','other','request')),
  description text check (length(description) <= 1000),
  approver text not null default 'none' check (approver in ('none','manager','owner','admin','hr','finance')),
  tasks text[] not null default '{}',
  days int not null default 3 check (days between 1 and 60),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.it_problems (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  description text check (length(description) <= 4000),
  root_cause text check (length(root_cause) <= 4000),
  workaround text check (length(workaround) <= 4000),
  status text not null default 'open' check (status in ('open','known_error','resolved')),
  created_at timestamptz not null default now(), resolved_at timestamptz,
  unique (company_id, no)
);
create table if not exists public.it_changes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  kind text not null default 'normal' check (kind in ('normal','standard','emergency')),
  risk text not null default 'medium' check (risk in ('low','medium','high')),
  reason text check (length(reason) <= 2000), plan text check (length(plan) <= 4000), rollback text check (length(rollback) <= 4000),
  starts_at timestamptz, ends_at timestamptz,
  requester uuid not null default auth.uid(), requester_name text,
  status text not null default 'draft' check (status in ('draft','submitted','approved','rejected','done','failed','cancelled')),
  approver_name text, decided_at timestamptz, decision_note text check (length(decision_note) <= 1000),
  result_note text check (length(result_note) <= 2000),
  created_at timestamptz not null default now(),
  unique (company_id, no),
  check (ends_at is null or starts_at is null or ends_at >= starts_at)
);
create index if not exists it_ticket_tasks_t on public.it_ticket_tasks(ticket_id);
create index if not exists it_ticket_tasks_co on public.it_ticket_tasks(company_id);
create index if not exists it_catalog_co on public.it_catalog(company_id);
create index if not exists it_problems_co on public.it_problems(company_id, status);
create index if not exists it_changes_co on public.it_changes(company_id, status);
create index if not exists it_tickets_problem on public.it_tickets(problem_id);
create index if not exists it_tickets_catalog on public.it_tickets(catalog_id);
create index if not exists it_tickets_approver on public.it_tickets(approver_user) where status = 'pending_approval';

alter table public.it_settings enable row level security;
alter table public.it_ticket_tasks enable row level security;
alter table public.it_catalog enable row level security;
alter table public.it_problems enable row level security;
alter table public.it_changes enable row level security;
create policy it_settings_all on public.it_settings for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_ticket_tasks_team on public.it_ticket_tasks for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_ticket_tasks_mine on public.it_ticket_tasks for select using (ticket_id in (select t.id from public.it_tickets t where t.requester = (select auth.uid())));
create policy it_catalog_read on public.it_catalog for select using (company_id in (select public.my_cos()));
create policy it_catalog_write on public.it_catalog for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_problems_all on public.it_problems for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_changes_all on public.it_changes for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
-- the approver of a catalog request sees it
create policy it_tickets_approver on public.it_tickets for select using (approver_user = (select auth.uid()));
grant select, insert, update, delete on public.it_settings, public.it_ticket_tasks, public.it_catalog, public.it_problems, public.it_changes to authenticated;

-- numbers and links
create or replace function public.it_numbers() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.no is null or btrim(new.no) = '' then new.no := public.next_doc_no(new.company_id, case tg_table_name when 'it_problems' then 'PRB' else 'CHG' end); end if;
  if tg_table_name = 'it_changes' and tg_op = 'INSERT' then new.requester_name := coalesce(new.requester_name, public.signer_name(new.company_id)); end if;
  return new;
end $$;
drop trigger if exists it_problems_no on public.it_problems;
create trigger it_problems_no before insert on public.it_problems for each row execute function public.it_numbers();
drop trigger if exists it_changes_no on public.it_changes;
create trigger it_changes_no before insert on public.it_changes for each row execute function public.it_numbers();
create or replace function public.it_tasks_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.it_tickets t where t.id = new.ticket_id and t.company_id = new.company_id) then raise exception 'الطلب ليس في منشأتك'; end if;
  if new.done and (tg_op = 'INSERT' or not old.done) then new.done_at := now(); new.done_by_name := public.signer_name(new.company_id);
  elsif not new.done then new.done_at := null; new.done_by_name := null; end if;
  return new;
end $$;
drop trigger if exists it_tasks_guard on public.it_ticket_tasks;
create trigger it_tasks_guard before insert or update on public.it_ticket_tasks for each row execute function public.it_tasks_guard();
create or replace function public.it_ticket_links_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.problem_id is not null and not exists(select 1 from public.it_problems p where p.id = new.problem_id and p.company_id = new.company_id) then raise exception 'المشكلة ليست في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists it_ticket_links_guard on public.it_tickets;
create trigger it_ticket_links_guard before insert or update of problem_id on public.it_tickets for each row execute function public.it_ticket_links_guard();

-- a ticket opened by the system (HR events) with its checklist
create or replace function public.it_ticket_system(p_company uuid, p_emp uuid, p_cat text, p_subject text, p_body text, p_tasks text[], p_days int) returns uuid
language plpgsql security definer set search_path = public as $$
declare tid uuid; t text; i int := 0;
begin
  insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, priority, subject, body, due_at)
  values (p_company, public.next_doc_no(p_company, 'IT'), coalesce((select auth.uid()), (select user_id from public.members where company_id = p_company and role = 'owner' limit 1)),
          'الموارد البشرية', p_emp, p_cat, 'high', left(p_subject, 200), left(p_body, 4000), now() + make_interval(days => p_days))
  returning id into tid;
  foreach t in array coalesce(p_tasks, '{}') loop
    i := i + 1;
    insert into public.it_ticket_tasks(ticket_id, company_id, title, sort) values (tid, p_company, left(t, 200), i);
  end loop;
  return tid;
end $$;

-- joiners and leavers (switched on per company in the IT settings)
create or replace function public.it_hr_events() returns trigger language plpgsql security definer set search_path = public as $$
declare st public.it_settings; tasks text[]; r record;
begin
  select * into st from public.it_settings where company_id = new.company_id;
  if not found then return new; end if;
  if tg_op = 'INSERT' and st.auto_onboard and (new.end_date is null or new.end_date >= public.riyadh_today()) then
    perform public.it_ticket_system(new.company_id, new.id, 'onboarding', 'موظف جديد: ' || new.full_name || ' (' || new.emp_no || ')',
      'يبدأ ' || coalesce(new.hire_date::text, '') || coalesce(' · ' || new.job_title, ''), st.onboard_tasks, 5);
  elsif tg_op = 'UPDATE' and st.auto_offboard and new.end_date is not null and old.end_date is null then
    tasks := st.offboard_tasks;
    for r in select system from public.it_access where employee_id = new.id and revoked_on is null loop tasks := tasks || ('إيقاف صلاحية: ' || r.system); end loop;
    for r in select tag, kind from public.it_assets where employee_id = new.id and status = 'assigned' loop tasks := tasks || ('استرجاع الجهاز: ' || r.tag); end loop;
    perform public.it_ticket_system(new.company_id, new.id, 'offboarding', 'انتهاء خدمة: ' || new.full_name || ' (' || new.emp_no || ')',
      'آخر يوم ' || new.end_date::text, tasks, greatest(1, least(30, new.end_date - public.riyadh_today() + 1)));
  end if;
  return new;
end $$;
drop trigger if exists it_hr_events on public.employees;
create trigger it_hr_events after insert or update of end_date on public.employees for each row execute function public.it_hr_events();

-- a catalog request: waits for its approver first when the item needs one
create or replace function public.it_catalog_order(p_item uuid, p_body text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.it_catalog; me uuid := (select auth.uid()); emp uuid; mgr uuid; appr uuid; tid uuid; t text; i int := 0;
begin
  select * into c from public.it_catalog where id = p_item and active;
  if not found or not public.is_member(c.company_id) then raise exception 'غير متاح'; end if;
  select employee_id into emp from public.members where company_id = c.company_id and user_id = me;
  if c.approver = 'manager' then
    select e.manager_id into mgr from public.employees e where e.id = emp;
    select m.user_id into appr from public.members m where m.company_id = c.company_id and m.employee_id = mgr limit 1;
    if appr is null then select user_id into appr from public.members where company_id = c.company_id and role = 'owner' limit 1; end if;
  elsif c.approver <> 'none' then
    select user_id into appr from public.members where company_id = c.company_id and (role = c.approver or c.approver = any(coalesce(extra_roles, '{}'))) and user_id <> me limit 1;
    if appr is null then select user_id into appr from public.members where company_id = c.company_id and role = 'owner' limit 1; end if;
  end if;
  insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, priority, subject, body, due_at, catalog_id, status, approver_user, approver_name)
  values (c.company_id, public.next_doc_no(c.company_id, 'IT'), me, public.signer_name(c.company_id), emp, c.category, 'normal', c.name, nullif(btrim(coalesce(p_body, '')), ''),
          now() + make_interval(days => c.days), c.id, case when appr is null then 'open' else 'pending_approval' end, appr,
          (select coalesce(e.full_name, '') from public.members m left join public.employees e on e.id = m.employee_id where m.company_id = c.company_id and m.user_id = appr))
  returning id into tid;
  foreach t in array c.tasks loop i := i + 1; insert into public.it_ticket_tasks(ticket_id, company_id, title, sort) values (tid, c.company_id, left(t, 200), i); end loop;
  return tid;
end $$;
create or replace function public.it_request_decide(p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare t public.it_tickets;
begin
  select * into t from public.it_tickets where id = p_id for update;
  if not found or t.status <> 'pending_approval' then raise exception 'الطلب ليس بانتظار الاعتماد'; end if;
  if not (t.approver_user = (select auth.uid()) or public.has_role(t.company_id, array['owner'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.requester = (select auth.uid()) and not public.has_role(t.company_id, array['owner']) then raise exception 'لا تعتمد طلبك بنفسك'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  update public.it_tickets set status = case when p_ok then 'open' else 'rejected' end, decided_at = now(),
         resolution = case when p_ok then resolution else btrim(p_note) end,
         due_at = case when p_ok then now() + (due_at - created_at) else due_at end where id = p_id;
end $$;

-- changes: submit, decide (not the requester), close
create or replace function public.it_change_step(p_id uuid, p_action text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.it_changes;
begin
  select * into c from public.it_changes where id = p_id for update;
  if not found or c.company_id not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_action = 'submit' then
    if c.status <> 'draft' then raise exception 'التغيير مُرسل من قبل'; end if;
    if coalesce(btrim(c.plan), '') = '' or (c.kind <> 'standard' and coalesce(btrim(c.rollback), '') = '') then raise exception 'اكتب خطة التنفيذ وخطة التراجع'; end if;
    update public.it_changes set status = case when kind = 'standard' then 'approved' else 'submitted' end,
           approver_name = case when kind = 'standard' then 'معتمد مسبقا (تغيير قياسي)' end, decided_at = case when kind = 'standard' then now() end where id = p_id;
  elsif p_action in ('approve','reject') then
    if c.status <> 'submitted' then raise exception 'التغيير ليس بانتظار الاعتماد'; end if;
    if c.requester = (select auth.uid()) and not public.has_role(c.company_id, array['owner']) then raise exception 'لا يعتمد صاحب التغيير تغييره'; end if;
    if c.risk = 'high' and not public.has_role(c.company_id, array['owner','admin']) then raise exception 'التغيير عالي الخطورة يعتمده المالك أو مدير النظام'; end if;
    if p_action = 'reject' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    update public.it_changes set status = case when p_action = 'approve' then 'approved' else 'rejected' end, approver_name = public.signer_name(c.company_id),
           decided_at = now(), decision_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  elsif p_action in ('done','failed','cancelled') then
    if p_action <> 'cancelled' and c.status <> 'approved' then raise exception 'لا يُنفذ تغيير قبل اعتماده'; end if;
    update public.it_changes set status = p_action, result_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  else raise exception 'إجراء غير معروف'; end if;
end $$;

-- link a ticket to a problem (tickets are written only by functions)
create or replace function public.it_ticket_problem(p_ticket uuid, p_problem uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.it_tickets where id = p_ticket;
  if c is null or c not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.it_tickets set problem_id = p_problem where id = p_ticket;
end $$;

-- service level per priority over a period
create or replace function public.it_sla_report(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x->>'o') from (select jsonb_build_object('priority', t.priority,
      'o', case t.priority when 'urgent' then 1 when 'high' then 2 when 'normal' then 3 else 4 end,
      'n', count(*), 'resolved', count(*) filter (where t.resolved_at is not null),
      'met', count(*) filter (where t.resolved_at is not null and t.resolved_at <= t.due_at),
      'late_open', count(*) filter (where t.resolved_at is null and t.status not in ('rejected','closed') and t.due_at < now()),
      'avg_hours', round(avg(extract(epoch from t.resolved_at - t.created_at) / 3600)::numeric, 1)) x
    from public.it_tickets t where t.company_id = p_company and t.created_at::date between p_from and p_to and t.status <> 'rejected' group by t.priority) z), '[]');
end $$;

revoke all on function public.it_ticket_problem(uuid, uuid), public.it_catalog_order(uuid, text), public.it_request_decide(uuid, boolean, text), public.it_change_step(uuid, text, text), public.it_sla_report(uuid, date, date) from public, anon;
grant execute on function public.it_ticket_problem(uuid, uuid), public.it_catalog_order(uuid, text), public.it_request_decide(uuid, boolean, text), public.it_change_step(uuid, text, text), public.it_sla_report(uuid, date, date) to authenticated;
revoke all on function public.it_numbers(), public.it_tasks_guard(), public.it_ticket_links_guard(), public.it_hr_events(), public.it_ticket_system(uuid, uuid, text, text, text, text[], int) from public, anon, authenticated;
notify pgrst, 'reload schema';
