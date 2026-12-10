-- 0231: the approval engine, second stage (owner's request 2026-12-10, after comparing with SAP Flexible Workflow and Oracle AMX):
-- a step may hold several roles or named people and approve when ANY of them acts or only when ALL named people act (parallel);
-- {manager: n} climbs the maker's manager chain n levels (employees.manager_id → the manager's login); a rule may apply to one
-- branch only; a step not acted on within the rule's hours is escalated (the system admin may then act, and the bell says so);
-- an approver on leave is covered by the existing approval delegations (0135); the authority matrix (0227) can generate rules;
-- and appr_stats reports how long approvals take. Requests already open keep their steps (old step shapes stay valid).

alter table public.appr_rules add column if not exists branch_id uuid references public.branches(id) on delete cascade;
alter table public.appr_rules add column if not exists escalate_hours int check (escalate_hours is null or escalate_hours between 1 and 720);
alter table public.appr_rules drop constraint if exists appr_rules_company_id_doc_type_min_amount_key;
create unique index if not exists appr_rules_uniq on public.appr_rules(company_id, doc_type, min_amount, coalesce(branch_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index if not exists appr_rules_branch on public.appr_rules(branch_id);
alter table public.appr_requests add column if not exists branch_id uuid;
alter table public.appr_requests add column if not exists escalate_hours int;
alter table public.appr_requests add column if not exists step_at timestamptz not null default now();
alter table public.appr_actions add column if not exists for_user uuid;

-- a member's roles, for delegation (someone acting for a holder of the role)
create or replace function public.appr_user_has_role(p_company uuid, p_user uuid, p_role text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user and (m.role = p_role or p_role = any(coalesce(m.extra_roles, '{}'))))
$$;
-- one step in the normal shape {roles:[], users:[], mode, label}; accepts the older {role} / {user}
create or replace function public.appr_norm(s jsonb) returns jsonb language sql immutable set search_path = public as $$
  select jsonb_build_object(
    'roles', coalesce(s->'roles', case when s ? 'role' then jsonb_build_array(s->>'role') else '[]'::jsonb end),
    'users', coalesce(s->'users', case when s ? 'user' then jsonb_build_array(s->>'user') else '[]'::jsonb end),
    'mode', coalesce(s->>'mode', 'any'), 'label', s->>'label')
$$;

create or replace function public.appr_rules_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare s jsonb; r text; u text;
begin
  for s in select * from jsonb_array_elements(new.steps) loop
    if s ? 'manager' then
      if coalesce((s->>'manager')::int, 0) not between 1 and 5 then raise exception 'مستويات المدراء من 1 إلى 5'; end if;
      continue;
    end if;
    s := public.appr_norm(s);
    if jsonb_array_length(s->'roles') + jsonb_array_length(s->'users') = 0 then raise exception 'كل خطوة تحتاج دورا أو شخصا'; end if;
    for r in select * from jsonb_array_elements_text(s->'roles') loop
      if r not in ('owner','admin','hr','finance','accountant','storekeeper','sales','purch') then raise exception 'دور غير معروف في خطوة الاعتماد'; end if;
    end loop;
    for u in select * from jsonb_array_elements_text(s->'users') loop
      if not exists(select 1 from public.members m where m.company_id = new.company_id and m.user_id::text = u) then raise exception 'المعتمد ليس في منشأتك'; end if;
    end loop;
    if s->>'mode' not in ('any','all') then raise exception 'نوع الخطوة: أي واحد أو الجميع'; end if;
    if s->>'mode' = 'all' and jsonb_array_length(s->'users') < 2 then raise exception 'خطوة «الجميع» تحتاج شخصين على الأقل'; end if;
  end loop;
  if new.branch_id is not null and not exists(select 1 from public.branches b where b.id = new.branch_id and b.company_id = new.company_id) then raise exception 'الفرع ليس في منشأتك'; end if;
  return new;
end $$;

-- the maker's manager chain becomes named steps when the request is made
create or replace function public.appr_expand(p_company uuid, p_maker uuid, p_steps jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s jsonb; out jsonb := '[]'; emp uuid; u uuid; i int;
begin
  for s in select * from jsonb_array_elements(p_steps) loop
    if not (s ? 'manager') then out := out || jsonb_build_array(public.appr_norm(s)); continue; end if;
    select m.employee_id into emp from public.members m where m.company_id = p_company and m.user_id = p_maker;
    for i in 1 .. (s->>'manager')::int loop
      select e.manager_id into emp from public.employees e where e.id = emp;
      exit when emp is null;
      select m.user_id into u from public.members m where m.company_id = p_company and m.employee_id = emp limit 1;
      out := out || jsonb_build_array(case when u is not null
        then jsonb_build_object('roles', '[]'::jsonb, 'users', jsonb_build_array(u), 'mode', 'any', 'label', coalesce(s->>'label', 'المدير') || case when i > 1 then ' ' || i else '' end, 'emp', emp)
        else jsonb_build_object('roles', jsonb_build_array('owner'), 'users', '[]'::jsonb, 'mode', 'any', 'label', 'المالك (المدير بلا حساب في وعد)', 'emp', emp) end);
    end loop;
  end loop;
  if jsonb_array_length(out) = 0 then out := jsonb_build_array(jsonb_build_object('roles', jsonb_build_array('owner'), 'users', '[]'::jsonb, 'mode', 'any', 'label', 'المالك')); end if;
  return out;
end $$;

-- the gated document's type, amount, company and branch
drop function if exists public.appr_doc_of(text, uuid);
create function public.appr_doc_of(p_table text, p_id uuid, out doc_type text, out amount numeric, out company_id uuid, out branch_id uuid)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_table = 'sales_invoices' then
    select case when s.doc_type = 'invoice' then 'sales_invoice' end, s.total, s.company_id, s.branch_id into doc_type, amount, company_id, branch_id
      from public.sales_invoices s where s.id = p_id and not coalesce(s.is_opening, false) and s.pos_shift_id is null;
  elsif p_table = 'sales_orders' then
    select case s.kind when 'order' then 'sales_order' else 'quote' end, s.total, s.company_id, s.branch_id into doc_type, amount, company_id, branch_id from public.sales_orders s where s.id = p_id;
  elsif p_table = 'credit_notes' then
    select 'credit_note', c.total, c.company_id, null::uuid into doc_type, amount, company_id, branch_id from public.credit_notes c where c.id = p_id;
  elsif p_table = 'payments' then
    select 'payment_out', p.amount, p.company_id, p.branch_id into doc_type, amount, company_id, branch_id from public.payments p where p.id = p_id and p.direction = 'out' and p.batch_id is null;
  elsif p_table = 'journal_entries' then
    select 'journal', (select coalesce(sum(l.debit), 0) from public.journal_lines l where l.entry_id = j.id), j.company_id, null::uuid into doc_type, amount, company_id, branch_id
      from public.journal_entries j where j.id = p_id and j.source = 'manual';
  elsif p_table = 'purchase_orders' then
    select 'purchase_order', o.total, o.company_id, o.branch_id into doc_type, amount, company_id, branch_id from public.purchase_orders o where o.id = p_id;
  elsif p_table = 'purchase_bills' then
    select 'purchase_bill', b.total, b.company_id, b.branch_id into doc_type, amount, company_id, branch_id from public.purchase_bills b where b.id = p_id and not coalesce(b.is_opening, false);
  end if;
end $$;
revoke all on function public.appr_doc_of(text, uuid) from public, anon, authenticated;

-- the rule for a document: a branch rule first, then the highest amount
create or replace function public.appr_rule_for(p_company uuid, p_type text, p_amount numeric, p_branch uuid) returns public.appr_rules
language sql stable security definer set search_path = public as $$
  select r.* from public.appr_rules r where r.company_id = p_company and r.doc_type = p_type and r.active and p_amount > r.min_amount
     and (r.branch_id is null or r.branch_id = p_branch)
   order by (r.branch_id is not null) desc, r.min_amount desc limit 1
$$;

create or replace function public.appr_gate() returns trigger language plpgsql security definer set search_path = public as $$
declare d record; rq uuid; r public.appr_rules;
begin
  if (select auth.uid()) is null then return null; end if;
  if not exists(select 1 from public.appr_rules x where x.company_id = new.company_id and x.active) then return null; end if;
  if tg_op = 'UPDATE' and coalesce((to_jsonb(new)->>tg_argv[0])::numeric, 0) <= coalesce((to_jsonb(old)->>tg_argv[0])::numeric, 0) then return null; end if;
  select * into d from public.appr_doc_of(tg_table_name, new.id);
  if d.doc_type is null then return null; end if;
  r := public.appr_rule_for(d.company_id, d.doc_type, d.amount, d.branch_id);
  if r.id is null then return null; end if;
  if exists(select 1 from public.appr_requests q where q.company_id = d.company_id and q.doc_id = new.id and q.status = 'done' and q.amount + 0.01 >= d.amount) then return null; end if;
  rq := nullif(current_setting('waad.appr_req', true), '')::uuid;
  if rq is not null and exists(select 1 from public.appr_requests q where q.id = rq and q.company_id = d.company_id and q.doc_type = d.doc_type and q.status = 'approved' and q.amount + 0.01 >= d.amount) then
    update public.appr_requests set status = 'done', doc_id = new.id, done_at = now() where id = rq;
    return null;
  end if;
  raise exception 'WAAD_APPR' using detail = jsonb_build_object('type', d.doc_type, 'amount', d.amount, 'branch', d.branch_id)::text, hint = 'يحتاج هذا المستند اعتمادا قبل إصداره';
end $$;

create or replace function public.appr_submit(p_company uuid, p_rpc text, p_args jsonb, p_title text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare q text := public.appr_call_sql(p_rpc); m text; det text; d jsonb; r public.appr_rules; id uuid; no text; dup public.appr_requests;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if q is null then raise exception 'هذا المستند يتجاوز حد الاعتماد، أنشئه من شاشته المعتادة ليُرسل للاعتماد'; end if;
  begin
    execute q using p_company, p_args;
    set constraints all immediate;
    raise exception 'WAAD_PROBE_OK';
  exception when others then
    get stacked diagnostics m = message_text, det = pg_exception_detail;
  end;
  set constraints all deferred;
  if m = 'WAAD_PROBE_OK' then raise exception 'هذا المستند لا يحتاج اعتمادا، احفظه مباشرة'; end if;
  if m is distinct from 'WAAD_APPR' then raise exception '%', m; end if;
  d := det::jsonb;
  r := public.appr_rule_for(p_company, d->>'type', (d->>'amount')::numeric, nullif(d->>'branch', '')::uuid);
  select * into dup from public.appr_requests where company_id = p_company and maker = (select auth.uid()) and rpc = p_rpc and args = p_args and status in ('pending','approved') limit 1;
  if found then return jsonb_build_object('id', dup.id, 'no', dup.no, 'type', dup.doc_type, 'amount', dup.amount, 'again', true); end if;
  no := public.next_doc_no(p_company, 'AP');
  insert into public.appr_requests(company_id, no, doc_type, amount, title, rpc, args, maker, maker_name, steps, branch_id, escalate_hours)
  values (p_company, no, d->>'type', (d->>'amount')::numeric, nullif(btrim(coalesce(p_title, '')), ''), p_rpc, p_args, (select auth.uid()), public.signer_name(p_company),
          public.appr_expand(p_company, (select auth.uid()), r.steps), nullif(d->>'branch', '')::uuid, r.escalate_hours)
  returning appr_requests.id into id;
  return jsonb_build_object('id', id, 'no', no, 'type', d->>'type', 'amount', (d->>'amount')::numeric);
end $$;

-- may the signed-in user act on the current step? returns whom he acts for ('' = for a role; null = may not)
create or replace function public.appr_acts_for(p public.appr_requests) returns text
language plpgsql stable security definer set search_path = public as $$
declare s jsonb; me uuid := (select auth.uid()); td date := public.riyadh_today(); u text; r text;
begin
  if p.status <> 'pending' or p.steps->p.step is null then return null; end if;
  s := public.appr_norm(p.steps->p.step);
  if public.has_role(p.company_id, array['owner']) then return ''; end if;
  if p.maker = me then return null; end if;
  if exists(select 1 from public.appr_actions a where a.request_id = p.id and a.actor = me) then return null; end if;
  if (s->'users') ? me::text then return me::text; end if;
  for r in select * from jsonb_array_elements_text(s->'roles') loop
    if public.has_role(p.company_id, array[r]) then return ''; end if;
  end loop;
  -- covering for someone on leave (approval delegations, 0135)
  for u in select dl.from_user::text from public.approval_delegations dl
            where dl.company_id = p.company_id and dl.to_user = me and td between dl.from_date and coalesce(dl.to_date, td) loop
    if (s->'users') ? u and not exists(select 1 from public.appr_actions a where a.request_id = p.id and a.step = p.step and a.for_user::text = u) then return u; end if;
    for r in select * from jsonb_array_elements_text(s->'roles') loop
      if public.appr_user_has_role(p.company_id, u::uuid, r) then return ''; end if;
    end loop;
  end loop;
  -- escalated: no one acted within the rule's hours → the system admin may act
  if p.escalate_hours is not null and now() > p.step_at + make_interval(hours => p.escalate_hours) and public.has_role(p.company_id, array['admin']) then return ''; end if;
  return null;
end $$;
create or replace function public.appr_can_act(p public.appr_requests) returns boolean
language sql stable security definer set search_path = public as $$ select public.appr_acts_for(p) is not null $$;

create or replace function public.appr_act(p_id uuid, p_ok boolean, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare p public.appr_requests; s jsonb; fu text; left_n int;
begin
  select * into p from public.appr_requests where id = p_id for update;
  if not found then raise exception 'غير موجود'; end if;
  if p.status <> 'pending' then raise exception 'الطلب ليس بانتظار الاعتماد'; end if;
  if p.maker = (select auth.uid()) and not public.has_role(p.company_id, array['owner']) then raise exception 'لا تعتمد مستندا طلبته بنفسك'; end if;
  fu := public.appr_acts_for(p);
  if fu is null then raise exception 'ليست خطوتك في هذا الاعتماد' using errcode = '42501'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  insert into public.appr_actions(request_id, company_id, step, actor, actor_name, ok, note, for_user)
  values (p.id, p.company_id, p.step, (select auth.uid()), public.signer_name(p.company_id), p_ok, nullif(btrim(coalesce(p_note, '')), ''), nullif(fu, '')::uuid);
  if not p_ok then update public.appr_requests set status = 'rejected', decided_at = now() where id = p.id; return 'rejected'; end if;
  s := public.appr_norm(p.steps->p.step);
  -- «all»: the step waits until every named person (or his delegate) approved; the owner's approval closes it
  if s->>'mode' = 'all' and not public.has_role(p.company_id, array['owner']) then
    select count(*) into left_n from jsonb_array_elements_text(s->'users') u(x)
     where not exists(select 1 from public.appr_actions a where a.request_id = p.id and a.step = p.step and a.ok and coalesce(a.for_user, a.actor)::text = u.x);
    if left_n > 0 then return 'waiting'; end if;
  end if;
  if p.step + 1 >= jsonb_array_length(p.steps) then update public.appr_requests set status = 'approved', decided_at = now() where id = p.id; return 'approved'; end if;
  update public.appr_requests set step = p.step + 1, step_at = now() where id = p.id; return 'next';
end $$;

create or replace function public.appr_inbox(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'no', p.no, 'type', p.doc_type, 'amount', p.amount, 'title', p.title, 'maker', p.maker_name,
      'step', p.step + 1, 'steps', jsonb_array_length(p.steps), 'at', p.created_at, 'step_at', p.step_at,
      'overdue', p.escalate_hours is not null and now() > p.step_at + make_interval(hours => p.escalate_hours)) order by p.created_at)
    from public.appr_requests p where p.company_id = p_company and p.status = 'pending' and public.appr_can_act(p)), '[]');
end $$;

-- how long approvals take: per document type and per approver
create or replace function public.appr_stats(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'types', coalesce((select jsonb_agg(x order by x->>'type') from (select jsonb_build_object('type', r.doc_type, 'n', count(*),
        'approved', count(*) filter (where r.status in ('approved','done')), 'rejected', count(*) filter (where r.status = 'rejected'),
        'pending', count(*) filter (where r.status = 'pending'),
        'avg_hours', round(avg(extract(epoch from r.decided_at - r.created_at) / 3600) filter (where r.decided_at is not null)::numeric, 1)) x
      from public.appr_requests r where r.company_id = p_company and r.created_at::date between p_from and p_to group by r.doc_type) z), '[]'),
    'people', coalesce((select jsonb_agg(x order by (x->>'avg_hours')::numeric desc nulls last) from (select jsonb_build_object('name', a.actor_name, 'n', count(*),
        'rejected', count(*) filter (where not a.ok),
        'avg_hours', round(avg(extract(epoch from a.at - coalesce((select max(b.at) from public.appr_actions b where b.request_id = a.request_id and b.step = a.step - 1), r.created_at)) / 3600)::numeric, 1)) x
      from public.appr_actions a join public.appr_requests r on r.id = a.request_id
     where a.company_id = p_company and a.at::date between p_from and p_to group by a.actor_name) z), '[]'),
    'waiting', coalesce((select jsonb_agg(jsonb_build_object('no', r.no, 'type', r.doc_type, 'amount', r.amount, 'days', (public.riyadh_today() - r.step_at::date), 'step', r.step + 1,
        'label', public.appr_norm(r.steps->r.step)->>'label') order by r.step_at)
      from public.appr_requests r where r.company_id = p_company and r.status = 'pending'), '[]'));
end $$;

-- the authority matrix (0227) generates approval rules: rows given a document type and an approver role
alter table public.doa_rules add column if not exists doc_type text check (doc_type is null or doc_type in ('sales_invoice','sales_order','quote','credit_note','payment_out','journal','purchase_order','purchase_bill'));
alter table public.doa_rules add column if not exists approver_role text check (approver_role is null or approver_role in ('owner','admin','hr','finance','accountant','storekeeper','sales','purch'));
alter table public.doa_rules add column if not exists second_role text check (second_role is null or second_role in ('owner','admin','hr','finance','accountant','storekeeper','sales','purch'));
create or replace function public.doa_apply(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
declare d public.doa_rules; n int := 0; st jsonb;
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  for d in select * from public.doa_rules where company_id = p_company and doc_type is not null and approver_role is not null loop
    st := jsonb_build_array(jsonb_build_object('role', d.approver_role, 'label', d.approver));
    if d.second_role is not null then st := st || jsonb_build_array(jsonb_build_object('role', d.second_role, 'label', coalesce(d.second_approver, d.second_role))); end if;
    update public.appr_rules set steps = st, active = true, note = 'من جدول الصلاحيات: ' || d.action
     where company_id = p_company and doc_type = d.doc_type and min_amount = coalesce(d.limit_from, 0) and branch_id is null;
    if not found then insert into public.appr_rules(company_id, doc_type, min_amount, steps, note) values (p_company, d.doc_type, coalesce(d.limit_from, 0), st, 'من جدول الصلاحيات: ' || d.action); end if;
    n := n + 1;
  end loop;
  return n;
end $$;

revoke all on function public.appr_stats(uuid, date, date), public.doa_apply(uuid) from public, anon;
grant execute on function public.appr_stats(uuid, date, date), public.doa_apply(uuid) to authenticated;
revoke all on function public.appr_user_has_role(uuid, uuid, text), public.appr_expand(uuid, uuid, jsonb), public.appr_rule_for(uuid, text, numeric, uuid),
  public.appr_acts_for(public.appr_requests), public.appr_norm(jsonb) from public, anon, authenticated;
notify pgrst, 'reload schema';
