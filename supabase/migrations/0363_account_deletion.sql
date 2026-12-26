-- 0363 — «حذف حسابي»: everyone with an account asks for its deletion from inside the system (phone apps: Apple guideline 5.1.1(v),
-- https://developer.apple.com/support/offering-account-deletion-in-your-app/ ; Google Play «account deletion»,
-- https://support.google.com/googleplay/android-developer/answer/13327111).
--   * only the person himself asks (account_delete_request); a manager has no function to do it for him.
--   * a member's request goes to the owner / admin of that company; an admin's or a co-owner's to another owner. Approval starts 7 days
--     in which the person, the owner or an admin can stop it. Then the daily job (account_delete_run_due) ends the membership in THAT
--     company and, when no other company, group, audit, law firm or Waad role uses the account, empties it.
--   * the only owner: his account and his company go together, so his request is a support request to Waad (as the privacy policy says).
--   * a person in no company at all (an external auditor and a law firm's lawyer too) asks for himself: nobody has to approve, the same 7 days
--     run, and his read-only access or his place in the firm ends with the account.
--   * a company still waiting for Waad's approval has nobody who could answer: the same 7 days without an answer. Its only member takes it with
--     him (it holds nothing but what he typed at sign-up); once it is active or paid for, the ordinary way applies again.
-- The sign-in row is never deleted, always EMPTIED (address, phone, name, password, identities, sessions, devices): approval rules,
-- delegations, tickets and the audit trail point at it and must stand. The name of who did what stays in the company's own records
-- (former_accounts, read by the change logs), as the law on keeping them allows, and the screen says so.
-- What stays: Personal Data Protection Law, Art. 4(5) (the right to ask for destruction) and Art. 18(2) (data a legal basis keeps for a
-- set period is destroyed after it): https://dgp.sdaia.gov.sa/wps/portal/pdp/knowledgecenter/details/PDPL ; Labor Law Art. 17 (the
-- employer keeps the records and files). 23 days to answer + 7 to wait = the 30 days Waad's privacy policy promises («إغلاق الحساب»).

create table if not exists public.account_deletions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid references public.companies(id) on delete cascade,   -- null: a person in no company
  user_id uuid references auth.users(id) on delete set null,
  employee_id uuid references public.employees(id) on delete set null,
  who text not null,
  role text not null,
  note text check (length(note) <= 1000),
  status text not null default 'open' check (status in ('open','approved','done','rejected','cancelled')),
  response text check (length(response) <= 1000),
  account_emptied boolean,
  due_on date not null default public.riyadh_today() + 23,
  run_at timestamptz,
  decided_by_name text,
  decided_at timestamptz,
  done_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index if not exists account_deletions_live on public.account_deletions(company_id, user_id) where status in ('open','approved');
create unique index if not exists account_deletions_live_alone on public.account_deletions(user_id) where company_id is null and status in ('open','approved');
create index if not exists account_deletions_co on public.account_deletions(company_id, created_at desc);
create index if not exists account_deletions_user on public.account_deletions(user_id);
create index if not exists account_deletions_emp on public.account_deletions(employee_id);
create index if not exists account_deletions_run on public.account_deletions(run_at) where status = 'approved';
-- the name an emptied account had in each company's records
create table if not exists public.former_accounts (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,   -- no foreign key: the name outlives the account
  who text not null,
  at timestamptz not null default now(),
  primary key (company_id, user_id)
);
do $$
declare t text; a text[] := public.ro_exempt();
begin
  foreach t in array array['account_deletions','former_accounts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);   -- only the functions below
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);   -- a person may leave a read-only company too
    if not t = any(a) then a := array_append(a, t); end if;
  end loop;
  execute format('create or replace function public.ro_exempt() returns text[] language sql immutable set search_path = public as %L', 'select ' || quote_literal(a::text) || '::text[]');
end $$;
revoke all on function public.ro_exempt() from public, anon, authenticated;
drop trigger if exists audit_account_deletions on public.account_deletions;
create trigger audit_account_deletions after insert or update or delete on public.account_deletions for each row execute function public.audit_trigger();

/* ---------- who decides, and what still uses an account ---------- */
-- the signed-in person may decide on a member of this company: an owner on anyone, an admin on anyone who is neither owner nor admin; never on himself
create or replace function public.account_delete_may(p_company uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(p_user is distinct from (select auth.uid()) and case
    when exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user and (m.role in ('owner','admin') or 'admin' = any(m.extra_roles)))
      then public.has_role(p_company, array['owner'])
    else public.has_role(p_company, array['owner','admin']) end, false)
$$;
-- what only somebody else can end: a company, Waad's team, a group he owns
create or replace function public.account_bound(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.members where user_id = p_user) or exists(select 1 from public.platform_admins where user_id = p_user)
      or exists(select 1 from public.company_groups where owner = p_user)
$$;
create or replace function public.account_in_use(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.account_bound(p_user) or exists(select 1 from public.law_firm_users where user_id = p_user and active)
      or exists(select 1 from public.group_readers where user_id = p_user and active)
      or exists(select 1 from public.audit_access a join auth.users u on lower(u.email) = lower(a.email) where u.id = p_user and a.active and a.expires_on >= public.riyadh_today())
$$;
create or replace function public.former_name(p_company uuid, p_user uuid) returns text
language sql stable security definer set search_path = public as $$ select who from public.former_accounts where company_id = p_company and user_id = p_user $$;
create or replace function public.account_co_pending(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$ select exists(select 1 from public.company_subscriptions s where s.company_id = p_company and s.status = 'pending') $$;
-- a company nobody has approved, paid for or joined yet, and he is its only member: it goes with him
create or replace function public.account_co_goes(p_company uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.company_subscriptions s where s.company_id = p_company and s.status = 'pending' and s.contract_start is null)
     and exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user and m.role = 'owner')
     and not exists(select 1 from public.members m where m.company_id = p_company and m.user_id <> p_user)
     and not exists(select 1 from public.platform_payments y where y.company_id = p_company)
     and not exists(select 1 from public.company_subscriptions x where x.sub_of = p_company)
$$;
-- what still names the person as an approver, a deputy or a responsible person, and what waits for him now, to be given to somebody else before
-- he leaves: only what is not zero. The keys are those of AD_USES in app/src/acctdel.js (shell_test.js compares them), and a test looks for new
-- approver columns that are missing here
create or replace function public.account_uses(p_company uuid, p_user uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with me as (select (select m.employee_id from public.members m where m.company_id = p_company and m.user_id = p_user) emp)
  select coalesce(jsonb_object_agg(x.k, x.n) filter (where x.n > 0), '{}') from me, lateral (values
    ('hr', (select count(*) from public.companies c where c.id = p_company and c.hr_manager = p_user)),
    ('steps', (select count(*) from public.workflows w where w.company_id = p_company and w.step_user = p_user) + (select count(*) from public.workflow_routes w where w.company_id = p_company and w.step_user = p_user)),
    ('forms', (select count(*) from public.request_forms f where f.company_id = p_company and f.active and (f.step_user = p_user or p_user = any(f.fulfil_users)))),
    ('rules', (select count(*) from public.purch_appr_rules r where r.company_id = p_company and r.approver_user = p_user and r.active)),
    ('owners', (select count(*) from public.cost_centers c where c.company_id = p_company and c.active and c.owner_user = p_user)),
    ('docs', (select count(*) from public.appr_rules r where r.company_id = p_company and r.active and exists(select 1 from jsonb_array_elements(r.steps) e where (public.appr_norm(e)->'users') ? p_user::text))),
    ('delegations', (select count(*) from public.approval_delegations g where g.company_id = p_company and p_user in (g.from_user, g.to_user) and coalesce(g.to_date, public.riyadh_today()) >= public.riyadh_today())),
    ('deputy', (select count(*) from public.companies c where c.id = p_company and c.perm_deputy = p_user)),
    ('depts', (select count(*) from public.dept_delegations g where g.company_id = p_company and g.user_id = p_user and coalesce(g.until, public.riyadh_today()) >= public.riyadh_today())),
    ('team', (select count(*) from public.employees e where e.company_id = p_company and e.manager_id = me.emp and (e.end_date is null or e.end_date >= public.riyadh_today()))),
    ('heads', (select count(*) from public.departments d where d.company_id = p_company and d.head_id = me.emp)),
    ('branches', (select count(*) from public.branches b where b.company_id = p_company and b.active and b.manager_id = me.emp)),
    ('projects', (select count(*) from public.projects j where j.company_id = p_company and j.manager_id = me.emp and j.status in ('active','on_hold'))),
    ('signers', (select count(*) from public.companies c where c.id = p_company and p_user = any(c.corr_signers))),
    ('chat', (select count(*) from public.companies c where c.id = p_company and p_user = any(c.chat_reviewers))),
    ('office', (select count(*) from public.exec_assistants a where a.company_id = p_company and a.active and (a.user_id = p_user or a.manager_emp = me.emp))),
    ('sales', (select count(*) from public.sales_settings t where t.company_id = p_company and p_user = any(t.rep_managers)) + (select count(*) from public.pos_sup_pins t where t.company_id = p_company and t.user_id = p_user)),
    ('it', (select count(*) from public.it_settings t where t.company_id = p_company and t.esc_user = p_user) + (select count(*) from public.it_groups g where g.company_id = p_company and g.active and g.lead_user = p_user)),
    ('systems', (select count(*) from public.it_systems y where y.company_id = p_company and y.active and y.owner_emp = me.emp)),
    ('cs', (select count(*) from public.cs_esc_rules r where r.company_id = p_company and r.active and r.notify_emp = me.emp) + (select count(*) from public.cs_teams t where t.company_id = p_company and t.lead_emp = me.emp)),
    ('face', (select count(*) from public.face_reviewers f where f.company_id = p_company and f.user_id = p_user)),
    ('grc', (select count(*) from public.grc_settings g where g.company_id = p_company and (g.audit_chief = p_user or exists(select 1 from public.gov_members v where v.id = g.wb_indep and v.user_id = p_user)))),
    -- waiting for him now
    ('w_requests', (select count(*) from public.requests r join public.employees e on e.id = r.employee_id where r.company_id = p_company and r.status = 'pending'
        and ((r.step_user = p_user and 'u' = any(r.route[r.step + 1:])) or (r.route[r.step + 1] = 'm' and e.manager_id = me.emp)
          or (r.route[r.step + 1] = 'n' and exists(select 1 from public.employees g where g.id = e.manager_id and g.manager_id = me.emp))
          or (r.route[r.step + 1] = 'h' and exists(select 1 from public.companies c where c.id = p_company and c.hr_manager = p_user))))),
    ('w_orders', (select count(distinct s.order_id) from public.po_appr_steps s join public.purchase_orders o on o.id = s.order_id where s.company_id = p_company and s.approver_user = p_user and s.done_at is null and o.appr = 'pending' and o.status = 'open')),
    ('w_docs', (select count(*) from public.appr_requests q where q.company_id = p_company and q.status = 'pending' and not exists(select 1 from public.appr_actions a where a.request_id = q.id and a.actor = p_user)
        and exists(select 1 from jsonb_array_elements(q.steps) with ordinality e(v, i) where e.i > q.step and (public.appr_norm(e.v)->'users') ? p_user::text))),
    ('w_it', (select count(*) from public.it_tickets t where t.company_id = p_company and t.status = 'pending_approval' and t.approver_user = p_user)
        + (select count(*) from public.it_changes c join public.it_change_approvals a on a.change_id = c.id where c.company_id = p_company and c.status = 'submitted' and a.user_id = p_user and a.ok is null)
        + (select count(*) from public.it_review_items i join public.it_reviews v on v.id = i.review_id where i.company_id = p_company and v.status = 'open' and i.reviewer_user = p_user and i.decision is null)),
    ('w_policies', (select count(*) from public.policy_drafts d where d.company_id = p_company and d.status = 'in_review' and p_user = any(d.approvers) and not exists(select 1 from public.policy_draft_votes v where v.draft_id = d.id and v.user_id = p_user))),
    ('w_reviews', (select count(*) from public.reviews v where v.company_id = p_company and v.reviewer_id = me.emp and v.status = 'draft')),
    ('w_rfqs', (select count(*) from public.rfq_committee c join public.rfqs q on q.id = c.rfq_id where c.company_id = p_company and c.user_id = p_user and q.status = 'open'))
  ) x(k, n)
$$;
revoke all on function public.account_delete_may(uuid, uuid), public.account_bound(uuid), public.account_in_use(uuid), public.former_name(uuid, uuid), public.account_co_pending(uuid), public.account_co_goes(uuid, uuid), public.account_uses(uuid, uuid) from public, anon, authenticated;

/* ---------- the person's side ---------- */
create or replace function public.account_delete_mine(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'owner', coalesce(m.role = 'owner', false) and not exists(select 1 from public.members o where o.company_id = p_company and o.role = 'owner' and o.user_id <> m.user_id),
    'co_owner', coalesce(m.role = 'owner', false),
    'pending', public.account_co_pending(p_company), 'goes', public.account_co_goes(p_company, me.id),
    'firm', p_company is null and exists(select 1 from public.law_firm_users f where f.user_id = me.id and f.active),
    'firm_last', p_company is null and exists(select 1 from public.law_firm_users f where f.user_id = me.id and f.active and f.role = 'manager'
                   and not exists(select 1 from public.law_firm_users o where o.firm_id = f.firm_id and o.role = 'manager' and o.active and o.user_id <> f.user_id)),
    'audit', p_company is null and exists(select 1 from public.audit_access a join auth.users u on lower(u.email) = lower(a.email) where u.id = me.id and a.active and a.expires_on >= public.riyadh_today()),
    'req', (select jsonb_build_object('id', d.id, 'status', d.status, 'at', d.created_at, 'due', d.due_on, 'run', (d.run_at at time zone 'Asia/Riyadh')::date, 'response', d.response, 'decided_at', d.decided_at)
              from public.account_deletions d where d.company_id is not distinct from p_company and d.user_id = me.id and d.status <> 'cancelled' order by d.created_at desc limit 1),
    'ticket', (select jsonb_build_object('status', t.status, 'at', t.created_at, 'reply', t.reply)
                 from public.support_tickets t where t.company_id = p_company and t.user_id = me.id and t.route = '#/deleteaccount' order by t.created_at desc limit 1))
    from (select (select auth.uid()) as id) me left join public.members m on m.company_id = p_company and m.user_id = me.id
   where me.id is not null and public.aal_ok_in(p_company) and (m.user_id is not null or p_company is null)
$$;

-- somebody whose service ended opens no company screen; the app asks which company his request goes to
create or replace function public.account_delete_ended() returns uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and not public.member_live(m.employee_id, m.role) order by m.created_at desc limit 1
$$;

create or replace function public.account_delete_request(p_company uuid, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid()); m public.members; w text; goes boolean; n text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if me is null or not coalesce(public.aal_ok_in(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(n) > 1000 then raise exception 'الملاحظة أطول من 1000 حرف'; end if;
  if p_company is null then
    if public.account_bound(me) then raise exception 'حسابك مرتبط بمنشأة أو جهة، فاطلب الحذف من داخلها'; end if;
    begin
      insert into public.account_deletions(company_id, user_id, who, role, note, status, run_at) values (null, me, '', 'none', n, 'approved', now() + interval '7 days');
    exception when unique_violation then raise exception 'طلبك وصل من قبل وهو قيد المعالجة'; end;
    return 'alone';
  end if;
  select * into m from public.members where company_id = p_company and user_id = me;
  if m.user_id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  goes := public.account_co_goes(p_company, me);
  if m.role = 'owner' and not goes and not exists(select 1 from public.members where company_id = p_company and role = 'owner' and user_id <> me) then
    if exists(select 1 from public.support_tickets where company_id = p_company and user_id = me and route = '#/deleteaccount' and status = 'open') then raise exception 'طلبك وصل من قبل وهو قيد المعالجة'; end if;
    insert into public.support_tickets(company_id, user_id, kind, subject, body, route)
    values (p_company, me, 'question', 'طلب حذف حساب المالك وبيانات المنشأة', 'أطلب حذف حسابي وبيانات منشأتي.' || coalesce(E'\n' || n, ''), '#/deleteaccount');
    return 'waad';
  end if;
  w := coalesce((select e.full_name || ' (' || e.emp_no || ')' from public.employees e where e.id = m.employee_id), (select u.email from auth.users u where u.id = me), '');
  begin
    if public.account_co_pending(p_company) then   -- nobody there can answer yet
      insert into public.account_deletions(company_id, user_id, employee_id, who, role, note, status, run_at) values (p_company, me, m.employee_id, case when goes then '' else w end, m.role, n, 'approved', now() + interval '7 days');
      return 'alone';
    end if;
    insert into public.account_deletions(company_id, user_id, employee_id, who, role, note) values (p_company, me, m.employee_id, w, m.role, n);
  exception when unique_violation then raise exception 'طلبك وصل من قبل وهو قيد المعالجة'; end;
  return 'company';
end $$;

create or replace function public.account_delete_cancel(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is null or not coalesce(public.aal_ok_in(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.account_deletions set status = 'cancelled', done_at = now() where company_id is not distinct from p_company and user_id = (select auth.uid()) and status in ('open','approved');
  if not found then raise exception 'لا يوجد طلب مفتوح'; end if;
end $$;

/* ---------- the company's side ---------- */
drop function if exists public.account_delete_list(uuid);
-- uses: what still names the person and stops working when he leaves, to be given to somebody else first
create or replace function public.account_delete_list(p_company uuid) returns table(id uuid, who text, role text, note text, status text, response text, account_emptied boolean, due_on date, run_on date, created_at timestamptz, decided_at timestamptz, decided_by_name text, may boolean, uses jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  return query select d.id, d.who, d.role, d.note, d.status, d.response, d.account_emptied, d.due_on, (d.run_at at time zone 'Asia/Riyadh')::date, d.created_at, d.decided_at, d.decided_by_name,
      d.status in ('open','approved') and public.account_delete_may(p_company, d.user_id),
      case when d.status in ('open','approved') then public.account_uses(p_company, d.user_id) end
    from public.account_deletions d where d.company_id = p_company and d.status <> 'cancelled' order by (d.status in ('open','approved')) desc, d.created_at desc limit 200;
end $$;

-- p_ok: approved, runs after 7 days → 'approved'; else 'rejected' with a reason
create or replace function public.account_delete_decide(p_id uuid, p_ok boolean, p_response text default null) returns text
language plpgsql security definer set search_path = public as $$
declare d public.account_deletions; r text := nullif(btrim(coalesce(p_response, '')), '');
begin
  select * into d from public.account_deletions where id = p_id for update;
  if d.company_id is null or not coalesce(public.has_role(d.company_id, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if d.status <> 'open' then raise exception 'عولج هذا الطلب من قبل'; end if;
  if d.user_id = (select auth.uid()) then raise exception 'لا تعالج طلبك بنفسك'; end if;
  if not public.account_delete_may(d.company_id, d.user_id) then raise exception 'حذف حساب المالك أو مدير النظام للمالك فقط' using errcode = '42501'; end if;
  if length(r) > 1000 then raise exception 'الرد أطول من 1000 حرف'; end if;
  if not coalesce(p_ok, false) and r is null then raise exception 'اكتب سبب الرفض ليصل إلى صاحب الطلب'; end if;
  update public.account_deletions set status = case when p_ok then 'approved' else 'rejected' end, response = r, decided_at = now(), decided_by_name = public.signer_name(d.company_id),
    run_at = case when p_ok then now() + interval '7 days' end where id = p_id;
  return case when p_ok then 'approved' else 'rejected' end;
end $$;

-- within the 7 days the owner or an admin can still stop it
create or replace function public.account_delete_stop(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare d public.account_deletions;
begin
  select * into d from public.account_deletions where id = p_id for update;
  if d.company_id is null or not public.account_delete_may(d.company_id, d.user_id) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if d.status <> 'approved' then raise exception 'لا يوجد طلب مفتوح'; end if;
  update public.account_deletions set status = 'open', run_at = null, decided_at = null, decided_by_name = null, response = null where id = p_id;
end $$;

-- a membership ended some other way: the request about it is over (added again later, the person asks again if he still wants it)
create or replace function public.account_delete_member_gone() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.account_deletions set status = 'cancelled', done_at = now(), response = 'أُلغي دخوله إلى المنشأة قبل التنفيذ' where company_id = old.company_id and user_id = old.user_id and status in ('open','approved');
  return null;
end $$;
drop trigger if exists account_delete_member_gone on public.members;
create trigger account_delete_member_gone after delete on public.members for each row execute function public.account_delete_member_gone();

-- a sign-in issued before the emptying lives on for up to an hour: it opens no company, new or by invitation
create or replace function public.account_emptied_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from auth.users u where u.id = new.user_id and u.email = 'deleted-' || u.id || '@deleted.invalid') then raise exception 'حُذف هذا الحساب، فأنشئ حسابا جديدا' using errcode = '42501'; end if;
  return new;
end $$;
drop trigger if exists account_emptied_guard on public.members;
create trigger account_emptied_guard before insert on public.members for each row execute function public.account_emptied_guard();

/* ---------- a company removed whole: the body of platform_company_purge (0104), also for a company that goes with its only member ---------- */
create or replace function public.company_purge_do(p_company uuid, p_reason text, p_users boolean) returns void
language plpgsql security definer set search_path = public, auth as $$
declare c public.companies; s public.company_subscriptions; v_users uuid[] := '{}'; v_pass int; v_left int; v_t text;
begin
  select * into c from public.companies where id = p_company for update;
  select * into s from public.company_subscriptions where company_id = p_company;
  -- sign-in accounts that belong to this company only (never a Waad team account)
  if p_users then
    select coalesce(array_agg(distinct m.user_id), '{}') into v_users from public.members m
     where m.company_id = p_company
       and not exists (select 1 from public.members o where o.user_id = m.user_id and o.company_id <> p_company)
       and not exists (select 1 from public.platform_admins a where a.user_id = m.user_id);
  end if;
  update public.platform_payments set company_name = coalesce(company_name, c.name) where company_id = p_company;
  insert into public.company_deletions(company_name, registered_on, ended_on, deleted_by, deleted_by_email, users_removed, reason)
  values (c.name, (c.created_at at time zone 'Asia/Riyadh')::date, case when s.company_id is not null then public.sub_ended_on(s) end,
          auth.uid(), (select email from auth.users where id = auth.uid()), coalesce(array_length(v_users, 1), 0), nullif(btrim(coalesce(p_reason, '')), ''));
  perform set_config('waad.purge', 'on', true);
  -- table by table: rows that other rows still point to wait for the next pass (lines go with their documents)
  for v_pass in 1..12 loop
    v_left := 0;
    for v_t in select c2.table_name from information_schema.columns c2 join information_schema.tables t2 using (table_schema, table_name)
                where c2.table_schema = 'public' and c2.column_name = 'company_id' and t2.table_type = 'BASE TABLE'
                  and c2.table_name not in ('companies', 'platform_payments', 'company_deletions') loop
      begin
        execute format('delete from public.%I where company_id = $1', v_t) using p_company;
      exception when foreign_key_violation then v_left := v_left + 1;
      end;
    end loop;
    exit when v_left = 0;
  end loop;
  delete from public.companies where id = p_company;
  delete from auth.users where id = any(v_users);
  perform set_config('waad.purge', '', true);
end $$;
revoke all on function public.company_purge_do(uuid, text, boolean), public.account_emptied_guard() from public, anon, authenticated;
create or replace function public.platform_company_purge(p_company uuid, p_confirm text, p_reason text default null) returns void
language plpgsql security definer set search_path = public, auth as $$
declare c public.companies; s public.company_subscriptions;
begin perform public.platform_need('purge');
  perform public.platform_guard();
  select * into c from public.companies where id = p_company for update;
  if c.id is null then raise exception 'المنشأة غير موجودة'; end if;
  if btrim(coalesce(p_confirm, '')) <> btrim(c.name) then raise exception 'اكتب اسم المنشأة كما هو للتأكيد'; end if;
  select * into s from public.company_subscriptions where company_id = p_company;
  if s.company_id is not null and s.status <> 'suspended' and s.status <> 'pending' and public.sub_ended_on(s) is null then
    raise exception 'المنشأة شغّالة. أوقفها أولا ثم احذفها'; end if;
  perform public.company_purge_do(p_company, p_reason, true);
end $$;

/* ---------- the daily job ---------- */
-- the account as an empty number: nobody can sign in to it, and it says nothing about the person
create or replace function public.account_empty(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare em text := (select u.email from auth.users u where u.id = p_user); t text; c text; f text[] := '{}';
begin
  -- the name first, for every company whose records carry this account
  insert into public.former_accounts(company_id, user_id, who)
  select x.c, p_user, coalesce((select d.who from public.account_deletions d where d.company_id = x.c and d.user_id = p_user and d.who <> '' order by d.created_at desc limit 1), (select f.name from public.law_firm_users f where f.user_id = p_user), em, '—')
    from (select a.company_id as c from public.audit_log a where a.actor = p_user union select d.company_id from public.account_deletions d where d.user_id = p_user) x
   where x.c is not null and exists(select 1 from public.companies k where k.id = x.c)
  on conflict (company_id, user_id) do nothing;
  -- his places outside companies end with him: read-only audit access, groups he reads, his law firm (the messages keep their author's name)
  update public.audit_access set active = false where active and lower(email) = lower(em);
  update public.group_readers set active = false, removed_at = now() where user_id = p_user and active;
  update public.law_firm_requests set assigned_to = null where assigned_to = p_user and status in ('sent','accepted');
  delete from public.law_firm_users where user_id = p_user;
  update auth.users set email = 'deleted-' || p_user || '@deleted.invalid', encrypted_password = null where id = p_user;
  -- columns and tables of Supabase's own that a plain Postgres does not have
  foreach c in array array['raw_user_meta_data = ''{}''::jsonb','phone = null','banned_until = now() + interval ''100 years''','recovery_token = ''''','confirmation_token = ''''','email_change = ''''','email_change_token_new = ''''','email_change_token_current = ''''','reauthentication_token = ''''','phone_change = '''''] loop
    if exists(select 1 from information_schema.columns k where k.table_schema = 'auth' and k.table_name = 'users' and k.column_name = split_part(c, ' ', 1)) then f := f || c; end if;
  end loop;
  if f <> '{}' then execute 'update auth.users set ' || array_to_string(f, ', ') || ' where id = $1' using p_user; end if;
  foreach t in array array['auth.identities','auth.sessions','auth.mfa_factors','auth.one_time_tokens','public.push_devices','public.push_subscriptions','public.push_sent','public.push_tests','public.nav_prefs',
      'public.notif_settings','public.user_langs','public.mfa_recovery_codes','public.password_history','public.report_recipients'] loop
    if to_regclass(t) is not null then execute format('delete from %s where user_id = $1', t) using p_user; end if;
  end loop;
  update public.login_events set ip = null, ua = null where user_id = p_user;   -- when he signed in stays for the security log, from where does not
end $$;

-- nobody signed in can call it (revoked below): the job only
create or replace function public.account_delete_run_due() returns int
language plpgsql security definer set search_path = public as $$
declare d public.account_deletions; m public.members; e boolean; n int := 0;
begin
  for d in select * from public.account_deletions where status = 'approved' and run_at <= now() order by run_at for update skip locked loop
    begin
      if d.company_id is not null then
        select * into m from public.members where company_id = d.company_id and user_id = d.user_id;
        if d.decided_at is null and not public.account_co_goes(d.company_id, d.user_id) and (m.role = 'owner' or not public.account_co_pending(d.company_id)) then
          -- it started without an answer because the company waited for approval, and that has changed: the ordinary way from here
          if m.role = 'owner' and not exists(select 1 from public.members where company_id = d.company_id and role = 'owner' and user_id <> d.user_id) then
            insert into public.support_tickets(company_id, user_id, kind, subject, body, route)
            select d.company_id, d.user_id, 'question', 'طلب حذف حساب المالك وبيانات المنشأة', 'أطلب حذف حسابي وبيانات منشأتي.' || coalesce(E'\n' || d.note, ''), '#/deleteaccount'
             where not exists(select 1 from public.support_tickets where company_id = d.company_id and user_id = d.user_id and route = '#/deleteaccount' and status = 'open');
            update public.account_deletions set status = 'cancelled', done_at = now() where id = d.id;
          else
            update public.account_deletions set who = case when who = '' then coalesce((select u.email from auth.users u where u.id = d.user_id), '') else who end, status = 'open', run_at = null, due_on = public.riyadh_today() + 23, created_at = now() where id = d.id;
          end if;
          continue;
        end if;
        if d.decided_at is null and m.role = 'owner' then   -- the company nobody approved goes with him
          update public.account_deletions set status = 'done', done_at = now(), company_id = null, employee_id = null where id = d.id;
          perform public.company_purge_do(d.company_id, 'طلب صاحبها حذف حسابه قبل تفعيلها', false);
          if not public.account_in_use(d.user_id) then perform public.account_empty(d.user_id); end if;
          update public.account_deletions set account_emptied = exists(select 1 from auth.users u where u.id = d.user_id and u.email = 'deleted-' || u.id || '@deleted.invalid') where id = d.id;
          n := n + 1;
          continue;
        end if;
        if m.role = 'owner' and not exists(select 1 from public.members where company_id = d.company_id and role = 'owner' and user_id <> d.user_id) then
          -- the other owner left meanwhile: a company is never left without one
          update public.account_deletions set status = 'rejected', done_at = now(), response = 'صرت المالك الوحيد للمنشأة، فقدّم الطلب من جديد ليصل إلى وعد' where id = d.id;
          continue;
        end if;
        update public.account_deletions set status = 'done', done_at = now() where id = d.id;   -- before the membership goes, so its trigger leaves this one
        delete from public.members where company_id = d.company_id and user_id = d.user_id;
      elsif public.account_bound(d.user_id) then
        -- asked while in no company, joined one meanwhile: the account is needed there, nothing was deleted
        update public.account_deletions set status = 'cancelled', done_at = now() where id = d.id;
        continue;
      else
        update public.account_deletions set status = 'done', done_at = now() where id = d.id;
      end if;
      e := d.user_id is not null and not case when d.company_id is null then public.account_bound(d.user_id) else public.account_in_use(d.user_id) end;
      if e then perform public.account_empty(d.user_id); end if;
      update public.account_deletions set account_emptied = e where id = d.id;
      n := n + 1;
    exception when others then raise warning 'account deletion %: %', d.id, sqlstate;   -- the others go on; this one is tried again tomorrow
    end;
  end loop;
  return n;
end $$;
revoke all on function public.account_empty(uuid), public.account_delete_run_due(), public.account_delete_member_gone() from public, anon, authenticated;
create or replace function public.retention_run_all() returns int
language plpgsql security definer set search_path = public as $$
declare c uuid; n int := 0;
begin
  perform public.face_purge();   -- 0362: the same daily job
  perform public.account_delete_run_due();   -- 0363
  for c in select id from public.companies where retention <> '{}'::jsonb loop perform public.retention_apply(c, true); n := n + 1; end loop;
  return n;
end $$;

/* ---------- the change logs keep the name ---------- */
do $$
declare f text; o regprocedure; s text; r text;
begin
  foreach f in array array['field_changes','field_changes_page','auditor_read','employee_changes','area_changes','budget_subs_list','chat_mentions','chat_kept','sugg_list','pos_shift_summary','tender_sheet','rfq_award_split'] loop
    for o in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f loop
      s := pg_get_functiondef(o); continue when s ~ 'former_name\(';
      r := case when f in ('tender_sheet','rfq_award_split') then replace(s, 'coalesce(e.full_name, u.email)', 'coalesce(e.full_name, public.former_name(r.company_id, u.id), u.email)')
           else regexp_replace(s, 'coalesce\(e\.full_name, (split_part\(u\.email::text, ''@'', 1\)|u\.email(?:::text)?)\)(\s*(?:\w+\s*)?from auth\.users u left join public\.members m on m\.user_id = u\.id and m\.company_id = ([\w.]+))',
                               'coalesce(e.full_name, public.former_name(\3, u.id), \1)\2', 'g') end;
      if r = s then raise exception '0363: % changed, the name of an emptied account is not read there', o; end if;
      execute r;
    end loop;
  end loop;
end $$;
create or replace function public.c19_uname(p_company uuid, p_user uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select e.full_name from public.members m join public.employees e on e.id = m.employee_id where m.company_id = p_company and m.user_id = p_user),
                  public.former_name(p_company, p_user), (select u.email from auth.users u where u.id = p_user), '') $$;
create or replace function public.user_label(p_company uuid, p_user uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select e.full_name from public.members m join public.employees e on e.id = m.employee_id where m.company_id = p_company and m.user_id = p_user),
                  public.former_name(p_company, p_user), (select u.email from auth.users u where u.id = p_user), '')
$$;

revoke all on function public.account_delete_ended(), public.account_delete_mine(uuid), public.account_delete_request(uuid, text), public.account_delete_cancel(uuid), public.account_delete_list(uuid), public.account_delete_decide(uuid, boolean, text), public.account_delete_stop(uuid) from public, anon;
grant execute on function public.account_delete_ended(), public.account_delete_mine(uuid), public.account_delete_request(uuid, text), public.account_delete_cancel(uuid), public.account_delete_list(uuid), public.account_delete_decide(uuid, boolean, text), public.account_delete_stop(uuid) to authenticated;

-- phone notices: a request to those who can decide on it, the answer to the person (0338's list, read by the notify job)
create or replace function public.f2_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language sql stable security definer set search_path = public as $$
  select t.user_id, 'ptest:' || t.id, 'تنبيه تجريبي من وعد', 'وصل التنبيه إلى هذا الجهاز. تصلك بالطريقة نفسها تذكيرات الجلسات والاعتمادات.', '#/profile'
    from public.push_tests t where t.at > now() - interval '1 day' and not exists(select 1 from public.push_sent p where p.user_id = t.user_id and p.key = 'ptest:' || t.id)
  union all
  select m.user_id, 'adel:' || d.id, 'طلب حذف حساب', 'وصل طلب حذف حساب من أحد المستخدمين، راجعه قبل نهاية مهلته.', '#/deleteaccount'
    from public.account_deletions d join public.members m on m.company_id = d.company_id and (m.role = 'owner' or (d.role not in ('owner','admin') and (m.role = 'admin' or 'admin' = any(m.extra_roles)))) and m.user_id is distinct from d.user_id
   where d.status = 'open' and d.created_at > now() - interval '2 days' and public.member_live(m.employee_id, m.role) and not exists(select 1 from public.push_sent p where p.user_id = m.user_id and p.key = 'adel:' || d.id)
  union all   -- nobody answered: 3 days before the date, and on it
  select m.user_id, case when d.due_on > public.riyadh_today() then 'adel3:' else 'adeld:' end || d.id, 'طلب حذف حساب ينتظر ردك', case when d.due_on > public.riyadh_today() then 'اقترب آخر موعد للرد على طلب حذف حساب، راجعه الآن.' else 'حل آخر موعد للرد على طلب حذف حساب، راجعه الآن.' end, '#/deleteaccount'
    from public.account_deletions d join public.members m on m.company_id = d.company_id and (m.role = 'owner' or (d.role not in ('owner','admin') and (m.role = 'admin' or 'admin' = any(m.extra_roles)))) and m.user_id is distinct from d.user_id
   where d.status = 'open' and d.due_on between public.riyadh_today() - 2 and public.riyadh_today() + 3 and public.member_live(m.employee_id, m.role)
     and not exists(select 1 from public.push_sent p where p.user_id = m.user_id and p.key = case when d.due_on > public.riyadh_today() then 'adel3:' else 'adeld:' end || d.id)
  union all   -- one that started without an answer is said too: somebody else may have used an open session
  select d.user_id, 'adel' || left(d.status, 1) || ':' || d.id, case when d.decided_at is null then 'طلب حذف حسابك' else 'رد على طلب حذف حسابك' end,
         case when d.decided_at is null then 'وصل طلب حذف حسابك، ويُحذف بعد 7 أيام. إن لم تطلبه فافتح وعد وتراجع عنه.'
              when d.status = 'approved' then 'وافقت منشأتك. يُحذف حسابك بعد 7 أيام، وتستطيع التراجع قبلها.' else 'ردت منشأتك على طلبك، افتحه لتقرأ السبب.' end, '#/deleteaccount'
    from public.account_deletions d
   where d.status in ('approved','rejected') and (d.decided_at is not null or d.status = 'approved') and d.user_id is not null and coalesce(d.decided_at, d.created_at) > now() - interval '2 days' and not exists(select 1 from public.push_sent p where p.user_id = d.user_id and p.key = 'adel' || left(d.status, 1) || ':' || d.id)
$$;
revoke all on function public.f2_push_due() from public, anon, authenticated;
grant execute on function public.f2_push_due() to service_role;
notify pgrst, 'reload schema';
