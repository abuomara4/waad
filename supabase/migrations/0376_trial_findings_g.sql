-- 0376: what the trial company of 500 people found in projects, contracts, alerts, permissions and figures (findings G)
--   a check that a record is valid reads the facts, not what the person saving may read (cost centre, manager, head of department, sick note)
--   a project manager picks the client, the subcontractor and the material by name; whoever is given a project task sees it and reports on it
--   the storekeeper sees the site's material requests and issues what he has; the project's entries carry the project's branch
--   whoever is waited for, and whoever asked, is told: one bell for all of it (waited_bell), gone when done
--   a contract that renews itself is renewed for the agreed term, with a record, and is announced before the notice deadline
--   nothing is deleted; amounts, dates and accounts of posted entries never change

create or replace function public.c76_patch(p_fn text, p_from text, p_to text, p_n int default 1) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_to in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> p_n then raise exception 'c76_patch: % has the text % times (expected %)', p_fn, n, p_n; end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.c76_patch(text, text, text, int) from public, anon, authenticated;

-- ---------- G3: the validity checks behind a save read the facts, whoever saves ----------
-- HR has no right to read cost centres, so every employee with one could not be saved; a check that read too little also let through what it should
-- stop (a sick note number used by a colleague, a stopped customer). They say yes or no only: no row is shown, and who may write stays with RLS.
do $$ declare f text; begin
  foreach f in array array['employees_profile_guard','employee_manager_guard','employee_shift_guard','department_guard','department_shift_guard','document_guard','contract_guard',
                           'requests_leave_guard','payroll_calc_guard','party_active_guard','item_active_guard','item_serial_guard','item_unit_guard','routing_qc_guard'] loop
    execute format('alter function public.%I() security definer', f);
    execute format('alter function public.%I() set search_path = public', f);
    execute format('revoke all on function public.%I() from public, anon, authenticated', f);
  end loop;
end $$;
select public.c76_patch('item_unit_guard', 'if new.barcode is not null and exists(', 'if new.barcode is not null and ((select auth.uid()) is null or new.company_id in (select public.my_cos())) and exists(');   -- another company's barcodes are not told
-- sales may write a contract's lines without reading the project's claims: «an approved claim locks them» asks this instead
create or replace function public.project_billed(p_project uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(exists(select 1 from public.project_claims c where c.project_id = p_project and c.status = 'approved' and c.kind <> 'advance'
                          and (c.company_id in (select public.perm_cos('sales')) or c.company_id in (select public.proj_cos()))), false) $$;
revoke all on function public.project_billed(uuid) from public, anon;
grant execute on function public.project_billed(uuid) to authenticated;
select public.c76_patch('project_boq_api_guard', 'if exists(select 1 from public.project_claims c where c.status = ''approved'' and c.kind <> ''advance''
             and c.project_id in (r.project_id, case when tg_op = ''UPDATE'' then old.project_id end)) then',
  'if public.project_billed(r.project_id) or public.project_billed(case when tg_op = ''UPDATE'' then old.project_id end) then');

-- ---------- G17: names only for whoever runs a project ----------
create or replace function public.proj_names(p_company uuid, p_kind text) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company) and public.module_on(p_company, 'proj') and (public.proj_can(p_company)
       or exists(select 1 from public.projects p where p.company_id = p_company and p.manager_id = public.my_employee(p_company))), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind in ('customer', 'supplier') then
    -- a representative who sees his own customers only (sales settings) finds those only
    return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'active', p.active is not false) order by p.name) from public.parties p where p.company_id = p_company and p.kind = p_kind
      and (p_kind <> 'customer' or not coalesce(public.fin_can(p_company, 'sales'), false) or p_company not in (select public.rep_own_cos()) or p.sales_rep_id in (select public.my_emp_ids()))), '[]');
  elsif p_kind = 'item' then
    return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'active', i.active is not false) order by i.name) from public.items i where i.company_id = p_company and i.type = 'stock'), '[]');
  end if;
  raise exception 'النوع غير معروف';
end $$;
revoke all on function public.proj_names(uuid, text) from public, anon;
grant execute on function public.proj_names(uuid, text) to authenticated;

-- ---------- G18: a task given to somebody ----------
alter table public.project_tasks add column if not exists assigned_at timestamptz;
alter table public.project_tasks add column if not exists report_note text check (length(report_note) <= 1000);
alter table public.project_tasks add column if not exists reported_at timestamptz;
create or replace function public.project_tasks_given() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then new.assigned_at := case when new.assignee_id is not null then now() end; new.report_note := null; new.reported_at := null;
  elsif new.assignee_id is distinct from old.assignee_id then new.assigned_at := case when new.assignee_id is not null then now() end;
  else new.assigned_at := old.assigned_at; end if;
  return new;
end $$;
revoke all on function public.project_tasks_given() from public, anon, authenticated;
drop trigger if exists project_tasks_given on public.project_tasks;
create trigger project_tasks_given before insert or update on public.project_tasks for each row execute function public.project_tasks_given();
-- the person's own tasks in running projects: the task, the project's name and who to ask. Nothing else of the project
create or replace function public.my_project_tasks(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); td date := public.riyadh_today();
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if me is null or not public.module_on(p_company, 'proj') then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'status', t.status, 'start', t.start_date, 'due', t.due_date, 'late', t.status <> 'done' and coalesce(t.due_date < td, false),
      'note', t.report_note, 'stage', s.name, 'no', p.no, 'project', p.name, 'manager', m.full_name, 'manager_en', m.full_name_en) order by t.status = 'done', t.due_date nulls last, t.created_at)
    from public.project_tasks t join public.projects p on p.id = t.project_id left join public.project_milestones s on s.id = t.milestone_id left join public.employees m on m.id = p.manager_id
   where t.assignee_id = me and t.company_id = p_company and p.status = 'active' and p.closed_at is null and (t.status <> 'done' or t.reported_at > now() - interval '14 days')), '[]');
end $$;
revoke all on function public.my_project_tasks(uuid) from public, anon;
grant execute on function public.my_project_tasks(uuid) to authenticated;
create or replace function public.my_task_report(p_id uuid, p_status text, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare t public.project_tasks;
begin
  select x.* into t from public.project_tasks x join public.projects p on p.id = x.project_id where x.id = p_id and p.status = 'active' and p.closed_at is null for update of x;
  if t.id is null or not coalesce(t.assignee_id = public.my_employee(t.company_id) and public.module_on(t.company_id, 'proj'), false) then raise exception 'المهمة غير موجودة أو لم تعد مسندة إليك' using errcode = '42501'; end if;
  if coalesce(p_status, '') not in ('todo', 'doing', 'done') then raise exception 'اختر الحالة'; end if;
  if length(coalesce(p_note, '')) > 1000 then raise exception 'الملاحظة أطول من 1000 حرف'; end if;
  update public.project_tasks set status = p_status, report_note = coalesce(nullif(btrim(p_note), ''), report_note), reported_at = now() where id = p_id;
end $$;
revoke all on function public.my_task_report(uuid, text, text) from public, anon;
grant execute on function public.my_task_report(uuid, text, text) to authenticated;

-- ---------- G19: the site's material requests on the storekeeper's side, and part of a request ----------
alter table public.project_material_requests drop constraint if exists project_material_requests_status_check;
alter table public.project_material_requests add constraint project_material_requests_status_check check (status in ('requested', 'partial', 'issued', 'rejected'));
create index if not exists project_mr_open on public.project_material_requests(company_id) where status in ('requested', 'partial');
select public.c76_patch('project_site_guard', 'elsif old.status <> ''requested'' then', 'elsif old.status not in (''requested'', ''partial'') or (old.status = ''partial'' and current_setting(''waad.mr'', true) is distinct from ''1'') then');
create or replace function public.mr_scope_ids(p_company uuid) returns setof uuid language sql stable security definer set search_path = public as $$
  select m.id from public.project_material_requests m where m.company_id = p_company and coalesce(public.fin_can(p_company, 'stock') and public.module_on(p_company, 'proj'), false)
    and (p_company in (select public.unscoped_cos()) or m.id in (select public.scoped_docs('project_material_requests'))) $$;
revoke all on function public.mr_scope_ids(uuid) from public, anon, authenticated;
create or replace function public.site_requests(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company) and public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'project_no', p.no, 'project', p.name, 'needed_by', m.needed_by, 'note', m.note, 'status', m.status, 'reason', m.reason, 'at', m.created_at,
      'by', (select e.full_name from public.members u join public.employees e on e.id = u.employee_id where u.company_id = m.company_id and u.user_id = m.created_by),
      'lines', (select coalesce(jsonb_agg(jsonb_build_object('i', l.o - 1, 'item', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'qty', (l.x->>'qty')::numeric, 'issued', coalesce((l.x->>'issued')::numeric, 0),
            'stock', (select coalesce(sum(s.qty), 0) from public.stock_moves s join public.warehouses w on w.id = s.warehouse_id where s.item_id = i.id
                        and (p_company in (select public.unscoped_cos()) or w.branch_id is null or w.branch_id in (select public.scoped_branch_ids())))) order by l.o), '[]')
          from jsonb_array_elements(m.lines) with ordinality l(x, o) left join public.items i on i.id = (l.x->>'item')::uuid and i.company_id = m.company_id))
      order by m.status not in ('requested', 'partial'), m.needed_by nulls last, m.created_at desc)
    from public.project_material_requests m join public.projects p on p.id = m.project_id
   where m.id in (select public.mr_scope_ids(p_company)) and (m.status in ('requested', 'partial') or m.decided_at > now() - interval '60 days')), '[]');
end $$;
revoke all on function public.site_requests(uuid) from public, anon;
grant execute on function public.site_requests(uuid) to authenticated;
-- p_lines = [{"i": line number from 0, "qty": issued now}]; p_close: the rest will not be issued, with its reason
create or replace function public.mr_issue(p_id uuid, p_warehouse uuid, p_lines jsonb, p_close boolean default false, p_reason text default null) returns text
language plpgsql security definer set search_path = public as $$
declare m public.project_material_requests; l record; q numeric; lf numeric; nl jsonb; n int := 0; st text;
begin
  perform public.doc_scope_need('project_material_requests', p_id);
  select * into m from public.project_material_requests where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(m.company_id, 'stock');
  if m.status not in ('requested', 'partial') then raise exception 'تم البت في الطلب'; end if;
  if jsonb_typeof(coalesce(p_lines, '[]')) <> 'array' then raise exception 'اكتب الكمية المصروفة'; end if;
  -- somebody limited to branches issues from a warehouse of his (none named = his first one), or from one that serves every branch
  if public.branch_scope(m.company_id) is not null then
    if p_warehouse is null then select w.id into p_warehouse from public.warehouses w where w.company_id = m.company_id and w.active and w.branch_id in (select public.scoped_branch_ids()) order by w.is_default desc, w.code limit 1; end if;
    perform public.doc_scope_need('warehouses', (select w.id from public.warehouses w where w.id = coalesce(p_warehouse, public.wh_default(m.company_id)) and w.branch_id is not null));
  end if;
  nl := m.lines;
  for l in select (x->>'i')::int i, round((x->>'qty')::numeric, 3) qty from jsonb_array_elements(coalesce(p_lines, '[]')) x loop
    q := coalesce(l.qty, 0); if q = 0 then continue; end if;
    if q < 0 or l.i is null or l.i < 0 or nl->l.i is null then raise exception 'الكمية غير صحيحة'; end if;
    lf := (nl->l.i->>'qty')::numeric - coalesce((nl->l.i->>'issued')::numeric, 0);
    if q > lf then raise exception 'الكمية أكبر من المتبقي في الطلب (%)', trim_scale(lf); end if;
    perform public.stock_issue_project(m.project_id, jsonb_build_object('item', nl->l.i->>'item', 'qty', q, 'warehouse', p_warehouse, 'note', m.no));
    nl := jsonb_set(nl, array[l.i::text, 'issued'], to_jsonb(trim_scale(coalesce((nl->l.i->>'issued')::numeric, 0) + q))); n := n + 1;
  end loop;
  if n = 0 and not coalesce(p_close, false) then raise exception 'اكتب الكمية المصروفة'; end if;
  if not exists(select 1 from jsonb_array_elements(nl) x where (x->>'qty')::numeric > coalesce((x->>'issued')::numeric, 0)) then st := 'issued';
  elsif coalesce(p_close, false) then
    if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب عدم صرف الباقي'; end if;
    st := case when exists(select 1 from jsonb_array_elements(nl) x where coalesce((x->>'issued')::numeric, 0) > 0) then 'issued' else 'rejected' end;
  else st := 'partial'; end if;
  perform set_config('waad.mr', '1', true);
  update public.project_material_requests set lines = nl, status = st, reason = coalesce(nullif(btrim(coalesce(p_reason, '')), ''), reason), decided_by = (select auth.uid()), decided_at = now() where id = p_id;
  perform set_config('waad.mr', '', true);
  return st;
end $$;
revoke all on function public.mr_issue(uuid, uuid, jsonb, boolean, text) from public, anon;
grant execute on function public.mr_issue(uuid, uuid, jsonb, boolean, text) to authenticated;
-- the older call (issue it all, or refuse it): through the same door, so a part already issued is never issued twice
create or replace function public.mr_decide(p_id uuid, p_issue boolean, p_warehouse uuid default null, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare m public.project_material_requests;
begin
  perform public.doc_scope_need('project_material_requests', p_id);
  select * into m from public.project_material_requests where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(m.company_id, 'stock');
  if p_issue then
    perform public.mr_issue(p_id, p_warehouse, (select jsonb_agg(jsonb_build_object('i', o - 1, 'qty', (x->>'qty')::numeric - coalesce((x->>'issued')::numeric, 0))) from jsonb_array_elements(m.lines) with ordinality t(x, o)), false, p_reason);
  else
    if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    perform public.mr_issue(p_id, p_warehouse, '[]', true, p_reason);
  end if;
end $$;
-- what was issued is written by the issue only, never by whoever asks
select public.c76_patch('project_site_guard', 'if tg_op = ''INSERT'' then new.no := public.next_doc_no(new.company_id, ''MR'');',
  'if current_setting(''waad.mr'', true) is distinct from ''1'' and jsonb_typeof(new.lines) = ''array'' then new.lines := coalesce((select jsonb_agg(x - ''issued'' order by o) from jsonb_array_elements(new.lines) with ordinality t(x, o)), ''[]''); end if;
    if tg_op = ''INSERT'' then new.no := public.next_doc_no(new.company_id, ''MR'');');

-- a request something was issued on is kept: the stock and its entry name it (it goes only with its project)
create or replace function public.project_mr_keep() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from jsonb_array_elements(case when jsonb_typeof(old.lines) = 'array' then old.lines else '[]' end) x where coalesce((x->>'issued')::numeric, 0) > 0)
     and exists(select 1 from public.projects p where p.id = old.project_id) and not public.purging() then raise exception 'صُرف من هذا الطلب: لا يُحذف'; end if;
  return old;
end $$;
revoke all on function public.project_mr_keep() from public, anon, authenticated;
drop trigger if exists project_mr_keep on public.project_material_requests;
create trigger project_mr_keep before delete on public.project_material_requests for each row execute function public.project_mr_keep();

-- ---------- G26: a project's documents and entries carry the project's branch ----------
-- The branch of its cost centre; when the company set none there, the branch its first progress bill was issued under. Null = company level, as before.
create or replace function public.project_branch(p_project uuid) returns uuid language sql stable security definer set search_path = public as $$
  select coalesce((select c.branch_id from public.projects p join public.cost_centers c on c.id = p.cost_center_id where p.id = p_project),
                  (select s.branch_id from public.project_claims k join public.sales_invoices s on s.id = k.invoice_id where k.project_id = p_project and k.status = 'approved' and s.branch_id is not null order by k.approved_at, k.id limit 1)) $$;
revoke all on function public.project_branch(uuid) from public, anon, authenticated;
select public.c76_patch('je_source_branch', 'select c.branch_id into b from public.projects p join public.cost_centers c on c.id = p.cost_center_id where p.id = p_source_id;
    if not found then
      select c.branch_id into b from public.project_equipment_logs g join public.projects p on p.id = g.project_id join public.cost_centers c on c.id = p.cost_center_id where g.id = p_source_id;
    end if;',
  'b := public.project_branch(coalesce((select g.project_id from public.project_equipment_logs g where g.id = p_source_id), p_source_id));');
-- the progress bill itself, and the two entries that move the down payment: one branch for the three
select public.c76_patch('claim_approve', 'cc uuid; vr numeric;', 'cc uuid; vr numeric; br uuid;');
select public.c76_patch('claim_approve', 'iid := public.post_sales_invoice_wh(c.company_id, jsonb_build_object(''party'', p.party_id,',
  'if public.project_branch(p.id) is not null then perform set_config(''waad.doc_branch'', txid_current()::text || '':'' || public.project_branch(p.id)::text, true); end if;
    iid := public.post_sales_invoice_wh(c.company_id, jsonb_build_object(''party'', p.party_id,');
select public.c76_patch('claim_approve', 'if c.kind = ''advance'' then
    perform public.post_journal(', 'perform set_config(''waad.doc_branch'', '''', true);
  br := case when iid is not null then (select s.branch_id from public.sales_invoices s where s.id = iid) else public.project_branch(p.id) end;
  if c.kind = ''advance'' then
    perform public.post_journal(');
select public.c76_patch('claim_approve', '''d'', c.net, ''cc'', cc), jsonb_build_object(''a'', ''2170'', ''c'', c.net)', '''d'', c.net, ''cc'', cc, ''br'', br), jsonb_build_object(''a'', ''2170'', ''c'', c.net, ''br'', br)');
select public.c76_patch('claim_approve', '''d'', c.advance_recovery), jsonb_build_object(''a'', ''4200'', ''c'', c.advance_recovery, ''cc'', cc)', '''d'', c.advance_recovery, ''br'', br), jsonb_build_object(''a'', ''4200'', ''c'', c.advance_recovery, ''cc'', cc, ''br'', br)');
select public.c76_patch('claim_credit', 'ao numeric; cc uuid;', 'ao numeric; cc uuid; br uuid;');
select public.c76_patch('claim_credit', 'cc := public.project_cc(p.id);', 'cc := public.project_cc(p.id);
  br := case when c.invoice_id is not null then (select s.branch_id from public.sales_invoices s where s.id = c.invoice_id) else public.project_branch(p.id) end;');
select public.c76_patch('claim_credit', '''d'', g), jsonb_build_object(''a'', ''4200'', ''c'', g, ''cc'', cc)', '''d'', g, ''br'', br), jsonb_build_object(''a'', ''4200'', ''c'', g, ''cc'', cc, ''br'', br)');
select public.c76_patch('claim_credit', '''d'', rr, ''cc'', cc), jsonb_build_object(''a'', ''2170'', ''c'', rr)', '''d'', rr, ''cc'', cc, ''br'', br), jsonb_build_object(''a'', ''2170'', ''c'', rr, ''br'', br)');

-- Entries posted before today: the branch is a dimension of the reports (owner's decision of 0272, which filled it on older entries the same way):
-- only an empty branch is filled, on project entries and their reversals; dates, accounts and amounts stay as posted. A year already closed is left
-- alone: its closing entry is made branch by branch from these lines.
-- The entries of a progress bill follow their bill, also when it has no branch: then they stay together where they are. The project's other entries
-- (hours, equipment) are filled only when every one of its bills has a branch, so a project never stands half in a branch and half outside it.
create or replace function public.project_branch_backfill() returns int language plpgsql set search_path = public as $$
declare n int; m int;
begin
  alter table public.journal_lines disable trigger jl_immutable;
  alter table public.journal_entries disable trigger je_immutable;
  create temp table _pb on commit drop as
    select j.id, case when k.invoice_id is not null then (select s.branch_id from public.sales_invoices s where s.id = k.invoice_id)
                      when exists(select 1 from public.project_claims q join public.sales_invoices s on s.id = q.invoice_id where q.project_id = pj.id and q.status = 'approved' and s.branch_id is null) then null
                      else public.project_branch(pj.id) end b
      from public.journal_entries j
      cross join lateral (select coalesce((select g.project_id from public.project_equipment_logs g where g.id = j.source_id), j.source_id) id) pj
      left join lateral (select c.invoice_id from public.project_claims c where c.project_id = pj.id and c.no is not null and position(' ' || c.no || ' ' in ' ' || j.memo || ' ') > 0 order by c.id limit 1) k on true
     where j.source = 'project' and j.reverses is null
       and not exists(select 1 from public.fiscal_closings f where f.company_id = j.company_id and f.status = 'closed' and j.date between f.year_start and f.year_end)
       and exists(select 1 from public.journal_lines l where l.entry_id = j.id and l.branch_id is null);
  insert into _pb select r.id, o.b from public.journal_entries r join _pb o on o.id = r.reverses
     where not exists(select 1 from public.fiscal_closings f where f.company_id = r.company_id and f.status = 'closed' and r.date between f.year_start and f.year_end);
  delete from _pb where b is null;
  update public.journal_lines l set branch_id = x.b from _pb x where l.entry_id = x.id and l.branch_id is null;
  get diagnostics n = row_count;
  update public.journal_entries j set branch_ids = array(select distinct l.branch_id from public.journal_lines l where l.entry_id = j.id and l.branch_id is not null order by 1) from _pb x where j.id = x.id;
  drop table _pb;
  alter table public.journal_lines enable trigger jl_immutable;
  alter table public.journal_entries enable trigger je_immutable;
  return n;
end $$;
revoke all on function public.project_branch_backfill() from public, anon, authenticated;
select public.project_branch_backfill();

-- ---------- G14: «renews by itself unless one side gives notice» does what it says ----------
alter table public.agreements add column if not exists renew_months int check (renew_months between 1 and 120);
-- the day somebody switched it on with a term; the job looks only at last days from then on. A contract that had ended before is a person's decision
alter table public.agreements add column if not exists renew_set_on date;
create or replace function public.agreements_renew_set() returns trigger language plpgsql set search_path = public as $$
begin
  new.renew_set_on := case when not (new.auto_renew and new.renew_months is not null) then null when tg_op = 'UPDATE' and old.auto_renew and old.renew_months is not null and old.renew_set_on is not null then old.renew_set_on else public.riyadh_today() end;
  return new;
end $$;
revoke all on function public.agreements_renew_set() from public, anon, authenticated;
drop trigger if exists agreements_renew_set on public.agreements;
create trigger agreements_renew_set before insert or update on public.agreements for each row execute function public.agreements_renew_set();
-- does the server renew this one? (agreements.js agSelf says the same)
create or replace function public.agreement_self(a public.agreements) returns boolean language sql stable set search_path = public as $$
  select coalesce(a.auto_renew and a.renew_months is not null and (a.lifecycle is null or a.lifecycle = 'signed') and a.end_date >= greatest(a.renew_set_on, public.riyadh_today() - 31), false) and a.renew_set_on is not null $$;
revoke all on function public.agreement_self(public.agreements) from public, anon, authenticated;
-- a signed contract is not made to renew itself afterwards, nor for another term; taking the mark off is allowed. The other steps as for its other terms
select public.c76_patch('agreements_cycle_lock', 'old.party_id, old.direction, old.kind, old.billing);', 'old.party_id, old.direction, old.kind, old.billing)
             or (coalesce(new.auto_renew, false) and (new.auto_renew, new.renew_months) is distinct from (old.auto_renew, old.renew_months));');
create table if not exists public.agreement_renewals (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  agreement_id uuid not null references public.agreements(id) on delete cascade,
  from_start date not null, from_end date not null, to_start date not null, to_end date not null, value numeric(14,2),
  auto boolean not null default false, by_user uuid, by_name text, at timestamptz not null default now(), unique (agreement_id, to_start));
create index if not exists agreement_renewals_co on public.agreement_renewals(company_id, at desc);
alter table public.agreement_renewals enable row level security;
revoke all on public.agreement_renewals from public, anon, authenticated;
grant select on public.agreement_renewals to authenticated;
drop policy if exists agreement_renewals_read on public.agreement_renewals;
create policy agreement_renewals_read on public.agreement_renewals for select to authenticated using (agreement_id in (select a.id from public.agreements a));
drop trigger if exists a0_ro_guard on public.agreement_renewals;
create trigger a0_ro_guard before insert or update or delete on public.agreement_renewals for each row execute function public.ro_guard();
-- whole months between two days of a term (1 Jan to 31 Dec = 12); null when it is not whole months
create or replace function public.term_months(p_from date, p_to date) returns int language sql immutable set search_path = public as $$
  select g from generate_series(1, 120) g where (p_from + make_interval(months => g))::date - 1 = p_to limit 1 $$;
revoke all on function public.term_months(date, date) from public, anon;
grant execute on function public.term_months(date, date) to authenticated;
create or replace function public.agreement_renew_do(p_id uuid, p_months int, p_auto boolean) returns date language plpgsql security definer set search_path = public as $$
declare a public.agreements; ns date; ne date; k int := p_months; f date; n int;
begin
  select * into a from public.agreements where id = p_id for update; ns := a.end_date + 1;
  -- months are counted from the first day of the first term, so a term from the 31st does not lose days month after month
  f := coalesce((select r.from_start from public.agreement_renewals r where r.agreement_id = a.id order by r.from_start limit 1), a.start_date);
  select g into n from generate_series(1, 2400) g where (f + make_interval(months => g))::date = ns limit 1;
  if n is null then f := ns; n := 0; end if;
  if k is null then k := coalesce(public.term_months(a.start_date, a.end_date), (select n - g from generate_series(0, n - 1) g where (f + make_interval(months => g))::date = a.start_date limit 1)); end if;
  ne := case when k is not null then (f + make_interval(months => n + k))::date - 1 else ns + (a.end_date - a.start_date) end;
  insert into public.agreement_renewals(company_id, agreement_id, from_start, from_end, to_start, to_end, value, auto, by_user, by_name)
    values (a.company_id, a.id, a.start_date, a.end_date, ns, ne, a.value, p_auto, (select auth.uid()), case when not p_auto then public.signer_name(a.company_id) end);
  update public.agreements set start_date = ns, end_date = ne, status = 'active' where id = a.id;
  -- its recurring invoice goes on with the contract: switched on again when it stopped because the term had ended (its next day is after the old
  -- last day, recurring_issue), not when a person paused it before that
  update public.recurring_invoices set end_date = ne, active = active or next_date > a.end_date where id = a.recurring_id and company_id = a.company_id and end_date = a.end_date;
  return ne;
end $$;
revoke all on function public.agreement_renew_do(uuid, int, boolean) from public, anon, authenticated;
create or replace function public.agreement_renew(p_id uuid, p_months int default null) returns date language plpgsql security definer set search_path = public as $$
declare a public.agreements;
begin
  select * into a from public.agreements where id = p_id;
  if a.id is null or not coalesce(public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end), false) then raise exception 'العقد غير موجود' using errcode = '42501'; end if;
  if a.end_date is null or a.status <> 'active' then raise exception 'يُجدد العقد الساري الذي له تاريخ نهاية'; end if;
  if a.lifecycle = 'signed' and not a.auto_renew then raise exception 'العقد موقّع ولا تُعدّل شروطه؛ أضف ملحقا أو عقدا جديدا'; end if;
  if a.lifecycle in ('legal_review', 'authority') then raise exception 'العقد قيد المراجعة؛ انتظر قرارها ثم جدّده'; end if;
  if p_months is not null and p_months not between 1 and 120 then raise exception 'مدة التجديد بين شهر و120 شهرا'; end if;
  -- a signed contract is renewed for the term it was signed with (its own length when none is written); another term is a new contract or an annex.
  -- One term ahead is enough: pressed again and again it would run for decades
  if a.lifecycle = 'signed' then
    if p_months is not null and p_months is distinct from coalesce(a.renew_months, public.term_months(a.start_date, a.end_date)) then raise exception 'العقد موقّع ولا تُعدّل شروطه؛ أضف ملحقا أو عقدا جديدا'; end if;
    if a.end_date >= public.riyadh_today() + coalesce(make_interval(months => a.renew_months), make_interval(days => a.end_date - a.start_date + 1)) then raise exception 'جُدد العقد لمدة قادمة؛ يُجدد مرة أخرى حين تقترب نهايته'; end if;
  end if;
  return public.agreement_renew_do(p_id, coalesce(p_months, a.renew_months), false);
end $$;
revoke all on function public.agreement_renew(uuid, int) from public, anon;
grant execute on function public.agreement_renew(uuid, int) to authenticated;
-- the server's daily work: the day after the last day, for the term agreed, one term in a run. No term written, or a contract that ended before it
-- was switched on or more than 31 days ago = nothing is assumed: a person decides. A training copy renews nothing.
create or replace function public.agreements_renew_due() returns int language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in select a.id, a.renew_months from public.agreements a join public.company_subscriptions s on s.company_id = a.company_id join public.companies c on c.id = a.company_id
            where a.auto_renew and a.status = 'active' and a.end_date < public.riyadh_today() and public.agreement_self(a) and not coalesce(a.archived, false)
              and c.sandbox_of is null and public.sub_phase(s) in ('live', 'grace') loop
    begin   -- one contract that cannot be saved never stops the others
      perform public.agreement_renew_do(r.id, r.renew_months, true); n := n + 1;
    exception when others then perform public.srv_err_note('cron', 'agreements_renew_due', sqlstate); end;
  end loop;
  return n;
end $$;
revoke all on function public.agreements_renew_due() from public, anon, authenticated;
-- a contract that renews itself for a known term does not «end»: it is not in this list; one whose term is not written is
drop function if exists public.agreements_due(uuid);
create function public.agreements_due(p_company uuid) returns table(id uuid, no text, title text, direction text, end_date date, days int, ask boolean) language sql stable security definer set search_path = public as $$
  select a.id, a.no, a.title, a.direction, a.end_date, (a.end_date - (select public.riyadh_today()))::int, a.auto_renew and a.renew_months is null and a.end_date >= (select public.riyadh_today())
    from public.agreements a
   where a.company_id = p_company and a.status = 'active' and a.end_date is not null and a.end_date <= (select public.riyadh_today()) + greatest(a.notice_days, 7) + case when a.auto_renew then 14 else 0 end
     and case when a.direction = 'sale' then (select public.fin_can(p_company, 'sales')) else (select public.fin_can(p_company, 'purch')) end and not public.agreement_self(a)
   order by a.end_date $$;
revoke all on function public.agreements_due(uuid) from public, anon;
grant execute on function public.agreements_due(uuid) to authenticated;

-- ---------- G1: a complaint through an authority, given to a service agent: she reads it and answers it, and no other ----------
drop policy if exists cs_reg_owner on public.cs_reg_complaints;
create policy cs_reg_owner on public.cs_reg_complaints for select to authenticated using (owner_emp in (select public.my_emp_ids()));
create or replace function public.cs_reg_reply(p_id uuid, p_response text, p_on date default null) returns void language plpgsql security definer set search_path = public as $$
declare c public.cs_reg_complaints; d date := coalesce(p_on, public.riyadh_today());
begin
  select * into c from public.cs_reg_complaints where id = p_id for update;
  if c.id is null or not coalesce(c.owner_emp = public.my_employee(c.company_id) and public.module_on(c.company_id, 'sales'), false) then raise exception 'الشكوى غير موجودة أو لم تعد مسندة إليك' using errcode = '42501'; end if;
  if c.status <> 'open' then raise exception 'سُجّل الرد على هذه الشكوى'; end if;
  if length(btrim(coalesce(p_response, ''))) < 3 then raise exception 'اكتب الرد المرسل للجهة'; end if;
  if d > public.riyadh_today() or d < c.received_on then raise exception 'تاريخ الرد بين يوم استلام الشكوى واليوم'; end if;
  update public.cs_reg_complaints set response = left(btrim(p_response), 5000), responded_on = d, status = 'responded', updated_at = now() where id = c.id;
end $$;
revoke all on function public.cs_reg_reply(uuid, text, date) from public, anon;
grant execute on function public.cs_reg_reply(uuid, text, date) to authenticated;

-- ---------- G21: injuries and corrective actions: one rule for the bell, the compliance page and the safety page ----------
create or replace function public.safety_due(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('gosi', count(*) filter (where s.kind in ('injury','illness') and s.severity <> 'first_aid' and s.gosi_reported_on is null),
                            'late', count(*) filter (where s.status = 'open' and s.action_due < public.riyadh_today()))
    from public.safety_incidents s where s.company_id = p_company
     and (s.employee_id is null or p_company in (select public.unscoped_cos()) or s.employee_id in (select public.scoped_emp_ids())) $$;
revoke all on function public.safety_due(uuid) from public, anon, authenticated;
select public.c76_patch('compliance_more', '(select count(*) from public.safety_incidents s where s.company_id = p_company and s.kind in (''injury'',''illness'') and s.severity <> ''first_aid'' and s.gosi_reported_on is null and s.occurred_on > td - 365)', '(public.safety_due(p_company)->>''gosi'')::int');
select public.c76_patch('compliance_more', '(select count(*) from public.safety_incidents s where s.company_id = p_company and s.status = ''open'' and s.action_due < td)', '(public.safety_due(p_company)->>''late'')::int');

-- ---------- G1, G14, G18, G19, G21, G23, G42: whoever is waited for, and whoever asked ----------
-- One call for the bell of every page: each part reads by the person (indexed) or by his own right, and says a number or a short list.
-- who I am and what I may do is asked once, not for every plan (5,000 employees: 1.3 s of every bell)
select public.c76_patch('maint_due', 'public.my_employee(p_company)', '(select public.my_employee(p_company))', 2);
select public.c76_patch('maint_due', '(public.maint_can(p_company)', '((select public.maint_can(p_company))');
create index if not exists risks_owner_user on public.risks(owner_user) where status = 'open';
create index if not exists corr_items_assignee on public.corr_items(assignee) where status = 'open';
create index if not exists sales_orders_online on public.sales_orders(company_id, decided_at) where decided_online;
create index if not exists project_co_decided on public.project_change_orders(company_id, decided_at) where decided_at is not null;
create index if not exists agreement_signatures_them on public.agreement_signatures(company_id, signed_at) where side = 'them' and status = 'signed';
create or replace function public.waited_bell(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := (select auth.uid()); emp uuid; td date := public.riyadh_today(); wk timestamptz := now() - interval '14 days'; r jsonb := '{}'; ph text;
  sales boolean; purch boolean; stock boolean; proj boolean; whole boolean;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select public.sub_phase(s) into ph from public.company_subscriptions s where s.company_id = p_company;
  if ph in ('locked', 'pending', 'closed') then return r; end if;
  emp := public.my_employee(p_company); whole := p_company in (select public.unscoped_cos());
  sales := coalesce(public.fin_can(p_company, 'sales'), false); purch := coalesce(public.fin_can(p_company, 'purch'), false); stock := coalesce(public.fin_can(p_company, 'stock'), false);
  proj := coalesce(public.module_on(p_company, 'proj'), false);
  -- a ticket of mine that waits for my answer
  if public.tier_ok(p_company, 'numow') then
    r := r || jsonb_build_object('it_wait', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'no', t.no) order by t.created_at), '[]') from public.it_tickets t where t.requester = me and t.company_id = p_company and t.status = 'waiting'));
  end if;
  -- the answer to what I asked
  r := r || jsonb_build_object('legal_ans', (select coalesce(jsonb_agg(jsonb_build_object('no', q.no, 'at', q.answered_at)), '[]') from public.legal_requests q where q.requester = me and q.company_id = p_company and q.answered_at > wk and q.status not in ('open', 'in_progress')),
    'support', (select coalesce(jsonb_agg(jsonb_build_object('t', left(t.subject, 80), 'at', t.replied_at)), '[]') from public.support_tickets t where t.user_id = me and t.company_id = p_company and t.replied_at > wk and t.reply is not null));
  -- given to me by name
  r := r || jsonb_build_object('corr', (select jsonb_build_object('n', count(*), 'late', count(*) filter (where x.reply_due < td)) from public.corr_items x where x.assignee = me and x.company_id = p_company and x.direction = 'in' and x.status = 'open'
                          and not exists(select 1 from public.corr_refs f where f.item_id = x.id and f.to_user = me and f.status = 'open')),
    'risks', (select count(*) from public.risks k where k.owner_user = me and k.company_id = p_company and k.status = 'open' and k.due < td and (select public.tier_ok(p_company, 'riyada'))));
  if emp is not null then
    r := r || jsonb_build_object('decisions', (select jsonb_build_object('n', count(*), 'late', count(*) filter (where g.due < td)) from public.gov_resolutions g where g.owner_emp = emp and g.company_id = p_company and g.status in ('open', 'in_progress')),
      'reg', (select jsonb_build_object('n', count(*), 'late', count(*) filter (where c.due_on <= td)) from public.cs_reg_complaints c where c.owner_emp = emp and c.company_id = p_company and c.status = 'open'
                and not (sales and coalesce(c.due_on <= td + 3, false))));   -- sales already hears of it there (cs_alerts)
    if proj then
      r := r || jsonb_build_object('tasks', (select jsonb_build_object('n', count(*), 'late', count(*) filter (where t.due_date < td)) from public.project_tasks t join public.projects p on p.id = t.project_id
                 where t.assignee_id = emp and t.company_id = p_company and t.status <> 'done' and p.status = 'active' and p.closed_at is null));
    end if;
  end if;
  -- the site asked for material; and what became of my own request
  if proj then
    if stock then r := r || jsonb_build_object('mr', (select jsonb_build_object('n', count(*), 'late', count(*) filter (where m.needed_by < td)) from public.project_material_requests m
        where m.company_id = p_company and m.status in ('requested', 'partial') and (whole or m.id in (select public.scoped_docs('project_material_requests'))))); end if;
    r := r || jsonb_build_object('mr_done', (select coalesce(jsonb_agg(jsonb_build_object('no', m.no, 'st', m.status, 'project', m.project_id, 'at', m.decided_at)), '[]') from public.project_material_requests m
        where m.company_id = p_company and m.created_by = me and m.decided_at > wk and m.decided_by is distinct from me and m.status <> 'requested'),
      -- the client answered a change order: the manager of the project, else whoever wrote it
      'co', (select coalesce(jsonb_agg(jsonb_build_object('no', o.no, 'ok', o.status = 'approved', 'project', o.project_id, 'at', o.decided_at)), '[]') from public.project_change_orders o join public.projects p on p.id = o.project_id
        where o.company_id = p_company and o.decided_at > wk and o.token is not null and coalesce((select u.user_id from public.members u where u.company_id = p_company and u.employee_id = p.manager_id limit 1), o.created_by) = me));
  end if;
  -- the customer answered a quote on his link: the representative, else whoever wrote it; until the order is closed
  if sales then
    r := r || jsonb_build_object('quotes', (select coalesce(jsonb_agg(jsonb_build_object('no', z.no, 'ok', z.ok, 'order', z.oid, 'order_no', z.ono, 'at', z.at)), '[]') from (select q.no, q.status <> 'rejected' ok, o.id oid, o.no ono, q.decided_at at
        from public.sales_orders q left join public.sales_orders o on o.quote_id = q.id and o.kind = 'order'
       where q.company_id = p_company and q.kind = 'quote' and q.decided_online and q.decided_at > wk and (o.id is null or o.status = 'open')
         and coalesce((select u.user_id from public.members u where u.company_id = p_company and u.employee_id = q.sales_rep_id limit 1), q.created_by) = me order by q.decided_at desc limit 10) z));
  end if;
  -- the other side signed: whoever looks after the contract
  if sales or purch then
    r := r || jsonb_build_object('signed', (select coalesce(jsonb_agg(jsonb_build_object('no', a.no, 'ours', a.lifecycle is distinct from 'signed', 'at', s.signed_at)), '[]') from public.agreement_signatures s join public.agreements a on a.id = s.agreement_id
        where s.company_id = p_company and s.side = 'them' and s.status = 'signed' and s.signed_at > wk and case when a.direction = 'sale' then sales else purch end
          and coalesce((select u.user_id from public.members u where u.company_id = p_company and u.employee_id = a.owner_id limit 1), a.created_by) = me),
      -- renews by itself: the last days to say no, and what was renewed
      'renew', (select coalesce(jsonb_agg(jsonb_build_object('no', a.no, 'end', a.end_date, 'last', a.end_date - a.notice_days, 'months', a.renew_months) order by a.end_date), '[]') from public.agreements a
        where a.company_id = p_company and a.status = 'active' and a.auto_renew and public.agreement_self(a) and td between a.end_date - a.notice_days - 14 and a.end_date - a.notice_days and case when a.direction = 'sale' then sales else purch end
          and coalesce((select u.user_id from public.members u where u.company_id = p_company and u.employee_id = a.owner_id and public.member_live(u.employee_id, u.role) limit 1), me) = me),   -- whoever looks after it; nobody named = whoever may renew
      'renewed', (select coalesce(jsonb_agg(jsonb_build_object('no', z.no, 'to', z.to_end, 'at', z.at)), '[]') from (select a.no, n.to_end, n.at from public.agreement_renewals n join public.agreements a on a.id = n.agreement_id
        where n.company_id = p_company and n.auto and n.at > wk and case when a.direction = 'sale' then sales else purch end
          and coalesce((select u.user_id from public.members u where u.company_id = p_company and u.employee_id = a.owner_id and public.member_live(u.employee_id, u.role) limit 1), me) = me order by n.at desc, a.no limit 5) z));
  end if;
  -- a law firm answered or wrote: whoever sent the request, or the legal team when he has left
  if p_company in (select public.legal_read_cos()) then
    r := r || jsonb_build_object('firm', (select count(*) from public.law_firm_requests q where q.company_id = p_company and q.id not in (select public.legal_hidden_ids())
        and (q.created_by = me or not exists(select 1 from public.members u where u.company_id = p_company and u.user_id = q.created_by and public.member_live(u.employee_id, u.role)))
        and (coalesce(q.answered_at > coalesce(q.company_seen_at, '-infinity'), false) or exists(select 1 from public.law_firm_messages m where m.request_id = q.id and m.side = 'firm' and m.created_at > coalesce(q.company_seen_at, '-infinity')))));
  end if;
  if coalesce(public.safety_can(p_company), false) then r := r || jsonb_build_object('safety', public.safety_due(p_company)); end if;
  -- maintenance: a plan with a person is his; without one, or once it is late, it is for whoever runs maintenance too
  r := r || jsonb_build_object('maint', (select jsonb_build_object('n', count(*), 'late', count(*) filter (where d.overdue)) from public.maint_due(p_company) d join public.maint_plans p on p.id = d.id
        where p.assignee_id is not distinct from emp or p.assignee_id is null or d.overdue));
  return r;
end $$;
revoke all on function public.waited_bell(uuid) from public, anon;
grant execute on function public.waited_bell(uuid) to authenticated;

-- the phone of the same person, once for each matter (push_sent)
create or replace function public.w76_push_due() returns table(user_id uuid, key text, title text, body text, url text) language sql stable security definer set search_path = public as $$
  select z.user_id, z.key, z.title, z.body, z.url from (
    select m.company_id, m.user_id, 'ptk:' || t.id || ':' || extract(epoch from t.assigned_at)::bigint, 'مهمة مشروع أُسندت إليك', t.title || coalesce(' · ' || t.due_date, ''), '#/mypmo'
      from public.project_tasks t join public.projects p on p.id = t.project_id join public.members m on m.company_id = t.company_id and m.employee_id = t.assignee_id
     where t.assigned_at > now() - interval '2 days' and t.status <> 'done' and p.status = 'active' and p.closed_at is null and public.member_live(m.employee_id, m.role)
    union all
    select m.company_id, t.requester, 'itw:' || t.id || ':' || extract(epoch from t.paused_at)::bigint, 'طلب دعم تقني ينتظر ردك', t.no || ' · ' || t.subject, '#/myit?id=' || t.id
      from public.it_tickets t join public.members m on m.company_id = t.company_id and m.user_id = t.requester
     where t.status = 'waiting' and t.paused_at > now() - interval '2 days' and public.member_live(m.employee_id, m.role)
    union all
    select m.company_id, q.requester, 'lga:' || q.id, 'وصل الرد على طلبك القانوني', q.no, '#/mylegal'
      from public.legal_requests q join public.members m on m.company_id = q.company_id and m.user_id = q.requester
     where q.answered_at > now() - interval '2 days' and q.status not in ('open', 'in_progress') and public.member_live(m.employee_id, m.role)
    union all
    select m.company_id, x.assignee, 'cor:' || x.id, 'معاملة واردة محالة إليك', coalesce(x.no, '') || case when x.conf = 'normal' then ' · ' || x.subject else '' end || coalesce(' · الرد قبل ' || x.reply_due, ''), '#/corr'
      from public.corr_items x join public.members m on m.company_id = x.company_id and m.user_id = x.assignee
     where x.direction = 'in' and x.status = 'open' and x.created_at > now() - interval '2 days' and x.created_by is distinct from x.assignee and public.member_live(m.employee_id, m.role)
    union all
    select m.company_id, m.user_id, 'reg:' || c.id, 'شكوى عبر جهة رسمية أُسندت إليك', c.no || coalesce(' · آخر موعد للرد ' || c.due_on, ''), '#/complaints'
      from public.cs_reg_complaints c join public.members m on m.company_id = c.company_id and m.employee_id = c.owner_emp
     where c.status = 'open' and c.created_at > now() - interval '2 days' and public.member_live(m.employee_id, m.role)
    union all
    select m.company_id, m.user_id, 'mnt:' || p.id || ':' || p.next_due, 'صيانة حان موعدها', p.title || ' · ' || p.next_due, '#/maintenance'
      from public.maint_plans p join public.members m on m.company_id = p.company_id and m.employee_id = p.assignee_id
     where p.active and p.next_due between public.riyadh_today() - 30 and public.riyadh_today() + 7 and public.member_live(m.employee_id, m.role)
    union all
    select m.company_id, z1.u, 'qok:' || z1.id, case when z1.ok then 'وافق العميل على عرض السعر' else 'اعتذر العميل عن عرض السعر' end, z1.no, '#/quotes'
      from (select q.id, q.no, q.status <> 'rejected' ok, q.company_id, coalesce((select u.user_id from public.members u where u.company_id = q.company_id and u.employee_id = q.sales_rep_id limit 1), q.created_by) u
              from public.sales_orders q where q.kind = 'quote' and q.decided_online and q.decided_at > now() - interval '2 days') z1
      join public.members m on m.company_id = z1.company_id and m.user_id = z1.u and public.member_live(m.employee_id, m.role)
    union all
    select m.company_id, m.user_id, 'agn:' || a.id || ':' || a.end_date, 'عقد يتجدد تلقائيا', coalesce(a.no, '') || ' · آخر موعد للإشعار بعدم التجديد ' || (a.end_date - a.notice_days), '#/agreements?s=renew'
      from public.agreements a join public.members m on m.company_id = a.company_id and m.user_id = coalesce((select u.user_id from public.members u where u.company_id = a.company_id and u.employee_id = a.owner_id limit 1), a.created_by)
     where a.status = 'active' and a.auto_renew and public.agreement_self(a) and public.riyadh_today() between a.end_date - a.notice_days - 14 and a.end_date - a.notice_days and public.member_live(m.employee_id, m.role)
  ) z(co, user_id, key, title, body, url) join public.company_subscriptions b on b.company_id = z.co join public.companies c on c.id = z.co
  where c.sandbox_of is null and public.sub_phase(b) in ('live', 'grace') and z.user_id in (select v.user_id from public.push_receivers v)
    and not exists(select 1 from public.push_sent s where s.user_id = z.user_id and s.key = z.key) $$;
revoke all on function public.w76_push_due() from public, anon, authenticated;
select public.c76_patch('notif_cat', 'when ''ginv'' then ''gov''', 'when ''itw'' then ''it'' when ''mnt'' then ''reminders'' when ''agn'' then ''reminders'' when ''ptk'' then ''reminders'' when ''lga'' then ''myreq''
    when ''ginv'' then ''gov''');

-- ---------- G5: the IT service table, with the same rule as its dashboard ----------
create or replace function public.it_sla_report(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public set timezone = 'Asia/Riyadh' as $$
begin
  if p_company not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x->>'o') from (select jsonb_build_object('priority', t.priority,
      'o', case t.priority when 'urgent' then 1 when 'high' then 2 when 'normal' then 3 else 4 end,
      'n', count(*), 'resolved', count(*) filter (where t.resolved_at is not null),
      'met', count(*) filter (where t.resolved_at is not null and t.resolved_at <= t.due_at),
      -- a ticket nobody answered counts once its answer is late: it was missing, so two late ones showed 100%
      'responded', count(*) filter (where t.response_due_at is not null and (t.first_response_at is not null or t.response_due_at < now())),
      'resp_met', count(*) filter (where t.first_response_at <= t.response_due_at),
      'avg_resp_hours', round(avg(extract(epoch from t.first_response_at - t.created_at) / 3600)::numeric, 1),
      'escalated', count(*) filter (where t.esc_level > 0),
      'late_open', count(*) filter (where t.resolved_at is null and t.status not in ('rejected','closed') and t.due_at < now()),
      'avg_hours', round(avg((extract(epoch from t.resolved_at - t.created_at) - t.paused_secs) / 3600)::numeric, 1)) x
    from public.it_tickets t where t.company_id = p_company and t.created_at::date between p_from and p_to and t.status <> 'rejected' group by t.priority) z), '[]');
end $$;
revoke all on function public.it_sla_report(uuid, date, date) from public, anon;
grant execute on function public.it_sla_report(uuid, date, date) to authenticated;
select public.c76_patch('it_dashboard', 'from t where first_response_at is not null and response_due_at is not null)', 'from t where response_due_at is not null and (first_response_at is not null or response_due_at < now()))');

-- ---------- G11: a due date before the day it was received is said as such ----------
select public.c76_patch('cs_reg_save', 'if coalesce(p_doc->>''status'', ''open'') in (''responded'',''closed'')', 'if due < rec then raise exception ''آخر موعد للرد قبل تاريخ استلام الشكوى''; end if;
  if nullif(p_doc->>''responded'', '''')::date < rec then raise exception ''تاريخ الرد قبل تاريخ استلام الشكوى''; end if;
  if coalesce(p_doc->>''status'', ''open'') in (''responded'',''closed'')');

-- ---------- G25: the report shows what was invoiced to a campaign's customers beside the value somebody guessed, by the rule of the campaigns page ----------
create or replace function public.campaign_invoiced(p_company uuid) returns table(campaign_id uuid, invoiced numeric) language sql stable security definer set search_path = public as $$
  with cu as (select distinct on (l.party_id) l.party_id p, l.campaign_id c, l.created_at ts, (l.created_at at time zone 'Asia/Riyadh')::date d from public.crm_leads l
               where l.company_id = p_company and l.campaign_id is not null and l.party_id is not null order by l.party_id, l.created_at, l.id),
  iv as (select cu.c, i.id, i.subtotal from cu join public.sales_invoices i on i.company_id = p_company and i.party_id = cu.p and i.status = 'posted' and not i.is_opening and i.date >= cu.d and i.created_at >= cu.ts)
  select x.c, round(sum(x.a), 2) from (select iv.c, iv.subtotal a from iv union all select iv.c, -n.subtotal from iv join public.credit_notes n on n.company_id = p_company and n.kind = 'sales' and n.doc_id = iv.id) x group by x.c $$;
revoke all on function public.campaign_invoiced(uuid) from public, anon, authenticated;
select public.c76_patch('marketing_figs', '''rev'', z.rv,', '''rev'', z.rv, ''inv'', coalesce((select i.invoiced from public.campaign_invoiced(p_company) i where i.campaign_id = z.id), 0),');

-- ---------- G46: a short press release is not «no text» ----------
select public.c76_patch('pr_release_move', 'if length(btrim(r.body)) < 20 then raise exception ''اكتب نص البيان أولا''; end if;', 'if length(btrim(coalesce(r.body, ''''))) = 0 then raise exception ''اكتب نص البيان أولا''; end if;
    if length(btrim(r.body)) < 20 then raise exception ''نص البيان قصير: اكتب 20 حرفا على الأقل''; end if;');

-- ---------- G24: an open critical risk, and one whose treatment is late, need attention ----------
select public.c76_patch('dept_figs', 'from public.risks where company_id = p_company and status = ''open'') rk,', 'from public.risks where company_id = p_company and status = ''open'') rk, (select count(*) from public.risks where company_id = p_company and status = ''open'' and likelihood * impact >= 15) rc, (select count(*) from public.risks where company_id = p_company and status = ''open'' and due < t) rl, (select max(t - due) from public.risks where company_id = p_company and status = ''open'' and due < t) rlo,');
select public.c76_patch('dept_figs', 'public.rpt_t(2, ''مؤشرات خطر تجاوزت الحد''', 'public.rpt_t(2, ''مخاطر حرجة مفتوحة'', ''Critical risks open'', ''#/grc?t=reg'', x.rc), public.rpt_t(2, ''مخاطر تأخرت معالجتها'', ''Risks whose treatment is late'', ''#/grc?t=reg'', x.rl, x.rlo), public.rpt_t(2, ''مؤشرات خطر تجاوزت الحد''');

-- ---------- G27: «employees» on every screen = who works today: started, and not gone ----------
select public.c76_patch('owner_report', '''staff'', (select count(*) from public.employees where public.rd_ok(id) and public.rb_ok(branch_id) and company_id = p_company and', '''staff'', (select count(*) from public.employees where public.rd_ok(id) and public.rb_ok(branch_id) and company_id = p_company and hire_date <= t and');
select public.c76_patch('owner_report', '''saudi'', (select count(*) from public.employees where public.rd_ok(id) and public.rb_ok(branch_id) and company_id = p_company and is_saudi and', '''saudi'', (select count(*) from public.employees where public.rd_ok(id) and public.rb_ok(branch_id) and company_id = p_company and is_saudi and hire_date <= t and');
select public.c76_patch('owner_report_x', 'into live from public.employees where company_id = p_company and', 'into live from public.employees where company_id = p_company and hire_date <= t and');
select public.c76_patch('own_dept_figs', 'e.department_id = d.id and (e.end_date is null', 'e.department_id = d.id and e.hire_date <= t and (e.end_date is null');
select public.c76_patch('dash_metric', 'when ''headcount'' then select count(*) into v from public.employees e where e.company_id = p_company and', 'when ''headcount'' then select count(*) into v from public.employees e where e.company_id = p_company and e.hire_date <= public.riyadh_today() and');
select public.c76_patch('dash_metric_sys', 'when ''headcount'' then select count(*) into v from public.employees e where e.company_id = p_company and', 'when ''headcount'' then select count(*) into v from public.employees e where e.company_id = p_company and e.hire_date <= public.riyadh_today() and');
select public.c76_patch('it_dashboard', '''employees'', (select count(*) from public.employees e where e.company_id = p_company and e.end_date is null)', '''employees'', (select count(*) from public.employees e where e.company_id = p_company and e.hire_date <= td and (e.end_date is null or e.end_date >= td))');
select public.c76_patch('kri_metric', 'from public.employees where company_id = p_company and hire_date <= td and (end_date is null or end_date > td)', 'from public.employees where company_id = p_company and hire_date <= td and (end_date is null or end_date >= td)');
select public.c76_patch('swot_suggest', 'into staff from public.employees where company_id = p_company and hire_date <= t and (end_date is null or end_date > t)', 'into staff from public.employees where company_id = p_company and hire_date <= t and (end_date is null or end_date >= t)');

-- ---------- G34: «behind its plan» on the project and in the report by one rule (10 points under the plan) ----------
select public.c76_patch('owner_report', '''late'', (select count(*) from public.pr_projects(p_company) x where coalesce(x.late_days, 0) > 0),', '''late'', (select count(*) from public.pr_projects(p_company) x where coalesce(x.late_days, 0) > 0),
      ''behind'', (select count(*) from public.projects j cross join lateral (select public.project_progress(j.id) g) y where j.company_id = p_company and j.status = ''active''
                  and (p_company in (select public.unscoped_cos()) or j.id in (select public.scoped_docs(''projects''))) and coalesce((y.g->>''actual'')::numeric, 0) + 10 < (y.g->>''planned'')::numeric),');

-- ---------- G39: a training copy is not a subscriber ----------
do $$ declare d text; begin
  d := pg_get_functiondef('public.platform_companies()'::regprocedure);
  if position('sandbox_of' in d) = 0 then
    if position('bill_mode text)' in d) = 0 or position('pl.included_employees, s.bill_mode' in d) = 0 then raise exception '0376: platform_companies has changed'; end if;
    drop function public.platform_companies();
    execute replace(replace(d, 'bill_mode text)', 'bill_mode text, sandbox_of uuid)'), 'pl.included_employees, s.bill_mode', 'pl.included_employees, s.bill_mode, c.sandbox_of');
    revoke all on function public.platform_companies() from public, anon;
    grant execute on function public.platform_companies() to authenticated;
  end if;
end $$;

-- ---------- G6: an outside board member is listed by his name, not by the first half of his e-mail («board») ----------
create or replace function public.board_name(p_company uuid, p_user uuid) returns text language sql stable security definer set search_path = public as $$
  select g.name from public.gov_members g where g.company_id = p_company and g.user_id = p_user order by g.until nulls first limit 1 $$;
revoke all on function public.board_name(uuid, uuid) from public, anon, authenticated;
select public.c76_patch(f, format('coalesce(e.full_name, split_part(u.email%s, ''@'', 1))', x), format('coalesce(e.full_name, public.board_name(p_company, m.user_id), split_part(u.email%s, ''@'', 1))', x))
  from (values ('it_review_start', ''), ('it_waad_access', ''), ('member_names', ''), ('chat_people', '::text')) v(f, x);

-- ---------- G29: the search finds contracts and board meetings by number or name ----------
select public.c76_patch('quick_find_more', '''project'', coalesce(', '''agr'', coalesce((select jsonb_agg(to_jsonb(x)) from (select a.id, a.no, a.title t from public.agreements a where a.company_id = p_company and position(q.v in public.cs_norm(concat_ws('' '', a.no, a.title))) > 0 order by a.created_at desc limit 4) x), ''[]''),
    ''meet'', coalesce((select jsonb_agg(to_jsonb(x)) from (select g.id, g.no, b.name t from public.gov_meetings g join public.gov_bodies b on b.id = g.body_id where g.company_id = p_company and position(q.v in public.cs_norm(concat_ws('' '', g.no, b.name))) > 0 order by g.at desc limit 4) x), ''[]''),
    ''project'', coalesce(');

drop function public.c76_patch(text, text, text, int);
notify pgrst, 'reload schema';
