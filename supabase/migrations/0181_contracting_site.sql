-- 0181 — contracting and site work (all-in-one roadmap, batch 3).
--  Subcontracts and their progress claims (cumulative work to date − earlier claims; retention held on each claim; approval makes
--  the supplier bill on the project's cost centre, account 5400, so the project's cost and the payables follow the books).
--  Daily site report, project documents (drawings, specs, permits — files counted in the company's storage), RFIs, task
--  dependencies + durations (the critical path is computed on the screen: app/src/cpm.js), site material requests (issued from
--  stock with stock_issue_project), equipment hours charged to the project (Dr 5250 project centre / Cr 5250 = moved from the
--  company's general equipment cost), snag list + handover date and defects-liability period, project templates, meeting minutes
--  with action items, and workers' housing (rooms, beds, who lives where) for HR.
--  Who: whoever runs projects (proj_can) or the project's own manager (proj_mgr, 0125); housing = owner/admin/HR (or hr_emp).

-- ================= subcontracts =================
create table if not exists public.subcontracts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  party_id uuid not null references public.parties(id),
  no text not null,
  scope text not null check (length(btrim(scope)) >= 3),
  value numeric(14,2) not null check (value > 0),          -- before VAT
  retention_pct numeric(5,2) not null default 0 check (retention_pct between 0 and 20),   -- a contract term, no legal rate
  vat_rate numeric(5,2) not null default 15 check (vat_rate in (0, 15)),
  status text not null default 'active' check (status in ('active','closed')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.subcontract_claims (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  subcontract_id uuid not null references public.subcontracts(id) on delete cascade,
  seq int not null,
  period_to date not null,
  work_to_date numeric(14,2) not null check (work_to_date >= 0),   -- cumulative value of the work done, before VAT
  prev numeric(14,2) not null default 0,
  this_gross numeric(14,2) not null default 0,
  retention numeric(14,2) not null default 0,
  status text not null default 'draft' check (status in ('draft','approved')),
  bill_id uuid references public.purchase_bills(id) on delete set null,
  retention_released boolean not null default false,
  note text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  approved_by uuid, approved_at timestamptz,
  unique (subcontract_id, seq)
);
create index if not exists subcontracts_company_id_fk on public.subcontracts(company_id);
create index if not exists subcontracts_project_id_fk on public.subcontracts(project_id);
create index if not exists subcontracts_party_id_fk on public.subcontracts(party_id);
create index if not exists subcontract_claims_company_id_fk on public.subcontract_claims(company_id);
create index if not exists subcontract_claims_bill_id_fk on public.subcontract_claims(bill_id);

create or replace function public.sc_save(p_project uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare c uuid := public.require_proj_of(p_project); sid uuid := nullif(p_doc->>'id', '')::uuid; v numeric := round((p_doc->>'value')::numeric, 2);
begin
  if not exists(select 1 from public.parties where id = (p_doc->>'party')::uuid and company_id = c and kind = 'supplier') then raise exception 'اختر مقاول الباطن من الموردين'; end if;
  if v is null or v <= 0 then raise exception 'أدخل قيمة العقد'; end if;
  if sid is null then
    insert into public.subcontracts(company_id, project_id, party_id, no, scope, value, retention_pct, vat_rate)
    values (c, p_project, (p_doc->>'party')::uuid, public.next_doc_no(c, 'SC'), btrim(p_doc->>'scope'), v, coalesce(nullif(p_doc->>'retention', '')::numeric, 0), coalesce(nullif(p_doc->>'vat', '')::numeric, 15))
    returning id into sid;
  else
    if not exists(select 1 from public.subcontracts where id = sid and project_id = p_project) then raise exception 'العقد غير موجود'; end if;
    if v < coalesce((select max(work_to_date) from public.subcontract_claims where subcontract_id = sid), 0) then raise exception 'القيمة أقل من الأعمال المطالب بها'; end if;
    update public.subcontracts set scope = btrim(p_doc->>'scope'), value = v, status = coalesce(nullif(p_doc->>'status', ''), status),
      retention_pct = case when exists(select 1 from public.subcontract_claims where subcontract_id = sid) then retention_pct else coalesce(nullif(p_doc->>'retention', '')::numeric, retention_pct) end
     where id = sid;
  end if;
  return sid;
end $$;

-- a draft claim: cumulative work to date; this claim = work to date − earlier claims; retention = this × %
create or replace function public.sc_claim_save(p_sub uuid, p_period_to date, p_work_to_date numeric, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.subcontracts; pv numeric; dr public.subcontract_claims; g numeric; nid uuid;
begin
  select * into s from public.subcontracts where id = p_sub for update;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_proj_of(s.project_id);
  if s.status <> 'active' then raise exception 'العقد مغلق'; end if;
  if p_work_to_date is null or p_work_to_date < 0 then raise exception 'أدخل قيمة الأعمال المنجزة حتى تاريخه'; end if;
  if p_work_to_date > s.value then raise exception 'الأعمال المنجزة أكبر من قيمة العقد (%)', s.value; end if;
  select coalesce(max(work_to_date), 0) into pv from public.subcontract_claims where subcontract_id = p_sub and status = 'approved';
  if p_work_to_date <= pv then raise exception 'الأعمال حتى تاريخه يجب أن تزيد على آخر مستخلص معتمد (%)', pv; end if;
  g := round(p_work_to_date - pv, 2);
  select * into dr from public.subcontract_claims where subcontract_id = p_sub and status = 'draft';
  if found then
    update public.subcontract_claims set period_to = p_period_to, work_to_date = round(p_work_to_date, 2), prev = pv, this_gross = g, retention = round(g * s.retention_pct / 100, 2), note = nullif(btrim(coalesce(p_note, '')), '')
     where id = dr.id returning id into nid;
  else
    insert into public.subcontract_claims(company_id, subcontract_id, seq, period_to, work_to_date, prev, this_gross, retention, note)
    values (s.company_id, p_sub, coalesce((select max(seq) from public.subcontract_claims where subcontract_id = p_sub), 0) + 1, p_period_to, round(p_work_to_date, 2), pv, g,
            round(g * s.retention_pct / 100, 2), nullif(btrim(coalesce(p_note, '')), '')) returning id into nid;
  end if;
  return nid;
end $$;

-- approval = the subcontractor's bill (this claim's work + VAT) on the project's cost centre; the retention stays unpaid on it
create or replace function public.sc_claim_approve(p_claim uuid, p_ref text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare cl public.subcontract_claims; s public.subcontracts; p public.projects; bid uuid;
begin
  select * into cl from public.subcontract_claims where id = p_claim for update;
  if not found then raise exception 'المستخلص غير موجود'; end if;
  select * into s from public.subcontracts where id = cl.subcontract_id;
  select * into p from public.projects where id = s.project_id;
  perform public.require_fin(cl.company_id, 'purch');
  if cl.status <> 'draft' then raise exception 'المستخلص معتمد'; end if;
  if cl.created_by = auth.uid() and not public.has_role(cl.company_id, array['owner']) then raise exception 'لا تعتمد مستخلصا أعددته بنفسك'; end if;
  bid := public.post_purchase_bill_wh(cl.company_id, jsonb_build_object('party', s.party_id, 'ref', coalesce(nullif(btrim(coalesce(p_ref, '')), ''), s.no || '-' || cl.seq),
    'date', least(public.riyadh_today(), greatest(cl.period_to, public.riyadh_today() - 30)), 'cost_center', public.project_cc(p.id),
    'note', 'مستخلص مقاول باطن ' || s.no || ' رقم ' || cl.seq || ' — ' || p.name || case when cl.retention > 0 then ' (محتجز ضمان ' || cl.retention || ')' else '' end,
    'lines', jsonb_build_array(jsonb_build_object('account', '5400', 'qty', 1, 'price', cl.this_gross, 'vat', s.vat_rate, 'desc', left(s.scope, 150) || ' — ' || cl.seq))));
  update public.subcontract_claims set status = 'approved', bill_id = bid, approved_by = auth.uid(), approved_at = now() where id = p_claim;
  return bid;
end $$;

create or replace function public.sc_retention_release(p_sub uuid) returns numeric
language plpgsql security definer set search_path = public as $$
declare s public.subcontracts; n numeric;
begin
  select * into s from public.subcontracts where id = p_sub;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(s.company_id, 'purch');
  select coalesce(sum(retention), 0) into n from public.subcontract_claims where subcontract_id = p_sub and status = 'approved' and not retention_released;
  update public.subcontract_claims set retention_released = true where subcontract_id = p_sub and status = 'approved';
  return n;
end $$;

-- ================= simple project records (direct writes: whoever runs projects or the project's manager) =================
create table if not exists public.project_daily_reports (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  date date not null,
  weather text, workers int check (workers is null or workers between 0 and 10000), equipment text,
  work_done text not null check (length(btrim(work_done)) >= 3),
  issues text, safety text, visitors text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (project_id, date)
);
create table if not exists public.project_docs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  kind text not null default 'drawing' check (kind in ('drawing','spec','contract','permit','report','other')),
  title text not null check (length(btrim(title)) >= 2),
  rev text, status text not null default 'current' check (status in ('current','superseded')),
  file_name text, mime text, data text, size int not null default 0 check (size between 0 and 5242880),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create table if not exists public.project_rfis (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  no text,
  subject text not null check (length(btrim(subject)) >= 3),
  question text not null check (length(btrim(question)) >= 3),
  asked_to text, due_date date, answer text, answered_on date,
  status text not null default 'open' check (status in ('open','answered','closed')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create table if not exists public.project_material_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  no text,
  needed_by date,
  lines jsonb not null default '[]',   -- [{item, qty, note}]
  note text,
  status text not null default 'requested' check (status in ('requested','issued','rejected')),
  reason text, decided_by uuid, decided_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create table if not exists public.project_equipment_logs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  date date not null,
  equipment text not null check (length(btrim(equipment)) >= 2),
  asset_id uuid references public.fixed_assets(id) on delete set null,
  hours numeric(8,2) not null check (hours > 0 and hours <= 24),
  rate numeric(12,2) not null check (rate >= 0),
  amount numeric(14,2) generated always as (round(hours * rate, 2)) stored,
  note text, entry_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create table if not exists public.project_snags (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  location text, description text not null check (length(btrim(description)) >= 3),
  responsible text, due_date date,
  status text not null default 'open' check (status in ('open','fixed','closed')),
  phase text not null default 'handover' check (phase in ('handover','defects')),
  closed_on date,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create table if not exists public.project_meetings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  date date not null, title text not null check (length(btrim(title)) >= 2),
  attendees text, minutes text,
  actions jsonb not null default '[]',   -- [{text, owner, due, done}]
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create table if not exists public.project_templates (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) >= 2),
  milestones jsonb not null default '[]',   -- [{name, weight, offset, days}]
  tasks jsonb not null default '[]',        -- [{title, ms (index), offset, days, deps: [indexes]}]
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
alter table public.project_tasks add column if not exists depends_on uuid[] not null default '{}';
alter table public.project_tasks add column if not exists duration_days int check (duration_days is null or duration_days between 0 and 3650);
alter table public.projects add column if not exists handover_date date;
alter table public.projects add column if not exists defects_months int check (defects_months is null or defects_months between 0 and 120);

do $$ declare t text;
begin
  foreach t in array array['project_daily_reports','project_docs','project_rfis','project_material_requests','project_equipment_logs','project_snags','project_meetings'] loop
    execute format('create index if not exists %I on public.%I(project_id)', t || '_project_id_fk', t);
    execute format('create index if not exists %I on public.%I(company_id)', t || '_company_id_fk', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_rw', t);
    execute format('create policy %I on public.%I for all using (public.proj_can(company_id) or public.proj_mgr(project_id)) with check ((public.proj_can(company_id) or public.proj_mgr(project_id)) and exists(select 1 from public.projects p where p.id = project_id and p.company_id = %I.company_id))', t || '_rw', t, t);
    execute format('drop policy if exists proj_module on public.%I', t);
    execute format('create policy proj_module on public.%I as restrictive for all using (public.module_on(company_id, %L)) with check (public.module_on(company_id, %L))', t, 'proj', 'proj');
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
  foreach t in array array['subcontracts','subcontract_claims'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('drop policy if exists proj_module on public.%I', t);
    execute format('create policy proj_module on public.%I as restrictive for all using (public.module_on(company_id, %L)) with check (public.module_on(company_id, %L))', t, 'proj', 'proj');
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;
create policy subcontracts_read on public.subcontracts for select using (public.proj_can(company_id) or public.fin_can(company_id, 'purch') or public.proj_mgr(project_id));
create policy subcontract_claims_read on public.subcontract_claims for select using (exists(select 1 from public.subcontracts s where s.id = subcontract_id));
create index if not exists project_equipment_logs_asset_id_fk on public.project_equipment_logs(asset_id);
create index if not exists project_equipment_logs_entry_id_fk on public.project_equipment_logs(entry_id);
alter table public.project_templates enable row level security;
drop policy if exists project_templates_rw on public.project_templates;
create policy project_templates_rw on public.project_templates for all using (public.proj_can(company_id)) with check (public.proj_can(company_id));
revoke all on public.project_templates from anon;
grant select, insert, update, delete on public.project_templates to authenticated;
create index if not exists project_templates_company_id_fk on public.project_templates(company_id);

-- numbers and a few rules the screens cannot be trusted with
create or replace function public.project_site_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'project_rfis' and tg_op = 'INSERT' then new.no := public.next_doc_no(new.company_id, 'RFI'); end if;
  if tg_table_name = 'project_material_requests' then
    if tg_op = 'INSERT' then new.no := public.next_doc_no(new.company_id, 'MR'); new.status := 'requested'; new.decided_by := null; new.decided_at := null; new.reason := null;
    elsif old.status <> 'requested' then raise exception 'تم البت في الطلب';
    elsif new.status <> old.status and current_setting('waad.mr', true) is distinct from '1' then raise exception 'يُصرف الطلب أو يُرفض من شاشته';
    end if;
  end if;
  if tg_table_name = 'project_equipment_logs' then
    if tg_op = 'UPDATE' and old.entry_id is not null and current_setting('waad.eq', true) is distinct from '1' then raise exception 'سُجلت التكلفة في الدفاتر — احذفها لعكسها'; end if;
    if tg_op = 'INSERT' then new.entry_id := null; end if;
  end if;
  if tg_table_name = 'project_docs' and tg_op = 'INSERT' then new.size := coalesce(length(new.data) * 3 / 4, 0); end if;
  return new;
end $$;
revoke all on function public.project_site_guard() from public, anon, authenticated;
drop trigger if exists project_rfis_site on public.project_rfis;
create trigger project_rfis_site before insert on public.project_rfis for each row execute function public.project_site_guard();
drop trigger if exists project_mr_site on public.project_material_requests;
create trigger project_mr_site before insert or update on public.project_material_requests for each row execute function public.project_site_guard();
drop trigger if exists project_eq_site on public.project_equipment_logs;
create trigger project_eq_site before insert or update on public.project_equipment_logs for each row execute function public.project_site_guard();
drop trigger if exists project_docs_site on public.project_docs;
create trigger project_docs_site before insert on public.project_docs for each row execute function public.project_site_guard();
drop trigger if exists files_quota on public.project_docs;
create trigger files_quota before insert on public.project_docs for each row execute function public.files_quota_guard();

-- a posted equipment charge removed → its entry is reversed
create or replace function public.project_eq_unpost() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.entry_id is not null then
    if not public.has_role(old.company_id, array['owner','admin','finance']) then raise exception 'تكلفة مرحّلة — يحذفها المالك أو الإدارة أو المالية'; end if;
    perform public.post_journal(old.company_id, public.riyadh_today(), 'عكس تكلفة معدات — ' || old.equipment, 'reversal', old.id,
      (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'cc', cost_center_id)) from public.journal_lines where entry_id = old.entry_id), old.entry_id);
  end if;
  return old;
end $$;
revoke all on function public.project_eq_unpost() from public, anon, authenticated;
drop trigger if exists project_eq_unpost on public.project_equipment_logs;
create trigger project_eq_unpost before delete on public.project_equipment_logs for each row execute function public.project_eq_unpost();

-- task dependencies stay inside the project and never loop
create or replace function public.project_task_deps_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(array_length(new.depends_on, 1), 0) = 0 then return new; end if;
  if new.id = any(new.depends_on) then raise exception 'المهمة لا تعتمد على نفسها'; end if;
  if exists(select 1 from unnest(new.depends_on) d where not exists(select 1 from public.project_tasks t where t.id = d and t.project_id = new.project_id)) then
    raise exception 'المهام السابقة من نفس المشروع فقط'; end if;
  if exists(with recursive up(id) as (select unnest(new.depends_on) union select unnest(t.depends_on) from public.project_tasks t join up on t.id = up.id) select 1 from up where id = new.id) then
    raise exception 'هذا الربط يصنع دائرة بين المهام'; end if;
  return new;
end $$;
revoke all on function public.project_task_deps_guard() from public, anon, authenticated;
drop trigger if exists project_task_deps on public.project_tasks;
create trigger project_task_deps before insert or update of depends_on on public.project_tasks for each row execute function public.project_task_deps_guard();

-- material request: issue every line from a warehouse (stock_issue_project), or reject with a reason
create or replace function public.mr_decide(p_id uuid, p_issue boolean, p_warehouse uuid default null, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare m public.project_material_requests; l jsonb;
begin
  select * into m from public.project_material_requests where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(m.company_id, 'stock');
  if m.status <> 'requested' then raise exception 'تم البت في الطلب'; end if;
  if p_issue then
    for l in select * from jsonb_array_elements(m.lines) loop
      perform public.stock_issue_project(m.project_id, jsonb_build_object('item', l->>'item', 'qty', l->>'qty', 'warehouse', p_warehouse, 'note', m.no));
    end loop;
  elsif length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الرفض';
  end if;
  perform set_config('waad.mr', '1', true);
  update public.project_material_requests set status = case when p_issue then 'issued' else 'rejected' end, reason = nullif(btrim(coalesce(p_reason, '')), ''),
    decided_by = auth.uid(), decided_at = now() where id = p_id;
  perform set_config('waad.mr', '', true);
end $$;

-- equipment hours charged to the project's cost centre (moved from the company's general equipment cost)
create or replace function public.project_equipment_post(p_project uuid, p_through date) returns int
language plpgsql security definer set search_path = public as $$
declare c uuid; r record; n int := 0; je uuid;
begin
  select company_id into c from public.projects where id = p_project;
  if c is null then raise exception 'المشروع غير موجود'; end if;
  perform public.require_fin(c, 'je');
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
  values (c, '5250', 'تكلفة المعدات', 'Equipment cost', 'exp', '5000', false) on conflict do nothing;
  perform set_config('waad.eq', '1', true);
  for r in select * from public.project_equipment_logs where project_id = p_project and entry_id is null and date <= p_through and amount > 0 order by date loop
    je := public.post_journal(c, r.date, 'تكلفة معدات على المشروع — ' || r.equipment || ' (' || r.hours || ' س)', 'project', r.id,
      jsonb_build_array(jsonb_build_object('a', '5250', 'd', r.amount, 'cc', public.project_cc(p_project)), jsonb_build_object('a', '5250', 'c', r.amount)));
    update public.project_equipment_logs set entry_id = je where id = r.id; n := n + 1;
  end loop;
  perform set_config('waad.eq', '', true);
  return n;
end $$;

-- templates: save a project's plan, or lay a template's plan on a project (dates from the project's start)
create or replace function public.project_template_save(p_project uuid, p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.projects; s date; ms jsonb; tk jsonb; tid uuid;
begin
  select * into p from public.projects where id = p_project;
  if not found then raise exception 'المشروع غير موجود'; end if;
  if not public.proj_can(p.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  s := coalesce(p.start_date, (select min(coalesce(start_date, due_date)) from public.project_tasks where project_id = p_project), public.riyadh_today());
  select coalesce(jsonb_agg(jsonb_build_object('name', name, 'weight', weight, 'offset', coalesce(start_date - s, 0), 'days', coalesce(end_date - coalesce(start_date, s) + 1, 0)) order by sort, start_date nulls last, name), '[]') into ms from public.project_milestones where project_id = p_project;
  with t as (select row_number() over (order by coalesce(start_date, due_date) nulls last, created_at) - 1 i, * from public.project_tasks where project_id = p_project)
  select coalesce(jsonb_agg(jsonb_build_object('title', t.title, 'offset', coalesce(t.start_date - s, 0), 'days', coalesce(t.duration_days, case when t.due_date is not null and t.start_date is not null then t.due_date - t.start_date + 1 end, 1),
      'ms', (select m.name from public.project_milestones m where m.id = t.milestone_id),
      'deps', (select coalesce(jsonb_agg(t2.i), '[]') from t t2 where t2.id = any(t.depends_on))) order by t.i), '[]') into tk from t;
  insert into public.project_templates(company_id, name, milestones, tasks) values (p.company_id, btrim(p_name), ms, tk)
  on conflict (company_id, name) do update set milestones = excluded.milestones, tasks = excluded.tasks returning id into tid;
  return tid;
end $$;

create or replace function public.project_template_apply(p_project uuid, p_template uuid) returns int
language plpgsql security definer set search_path = public as $$
declare p public.projects; t public.project_templates; s date; m jsonb; k jsonb; ids uuid[] := '{}'; nid uuid; i int := 0; d jsonb; deps uuid[];
begin
  select * into p from public.projects where id = p_project;
  if not found then raise exception 'المشروع غير موجود'; end if;
  if not public.proj_can(p.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into t from public.project_templates where id = p_template and company_id = p.company_id;
  if not found then raise exception 'القالب غير موجود'; end if;
  if exists(select 1 from public.project_tasks where project_id = p_project) or exists(select 1 from public.project_milestones where project_id = p_project) then
    raise exception 'المشروع فيه خطة — القالب يُطبق على مشروع جديد فقط'; end if;
  s := coalesce(p.start_date, public.riyadh_today());
  for m in select * from jsonb_array_elements(t.milestones) loop
    insert into public.project_milestones(company_id, project_id, name, weight, start_date, end_date, sort)
    values (p.company_id, p_project, m->>'name', coalesce((m->>'weight')::numeric, 0), s + coalesce((m->>'offset')::int, 0),
            case when coalesce((m->>'days')::int, 0) > 0 then s + coalesce((m->>'offset')::int, 0) + (m->>'days')::int - 1 end, i);
    i := i + 1;
  end loop;
  i := 0;
  for k in select * from jsonb_array_elements(t.tasks) loop
    deps := '{}';
    for d in select * from jsonb_array_elements(coalesce(k->'deps', '[]')) loop
      if (d::text)::int between 0 and coalesce(array_length(ids, 1), 0) - 1 then deps := deps || ids[(d::text)::int + 1]; end if;   -- only earlier tasks
    end loop;
    insert into public.project_tasks(company_id, project_id, title, start_date, due_date, duration_days, depends_on, milestone_id)
    values (p.company_id, p_project, k->>'title', s + coalesce((k->>'offset')::int, 0), s + coalesce((k->>'offset')::int, 0) + greatest(coalesce((k->>'days')::int, 1), 1) - 1,
            greatest(coalesce((k->>'days')::int, 1), 1), deps, (select id from public.project_milestones where project_id = p_project and name = k->>'ms' limit 1)) returning id into nid;
    ids := ids || nid; i := i + 1;
  end loop;
  return i;
end $$;

-- ================= workers' housing (HR) =================
create table if not exists public.housing_units (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) >= 2),
  location text, beds int not null check (beds between 1 and 2000),
  rent_month numeric(12,2) check (rent_month is null or rent_month >= 0),
  landlord text, contract_end date, note text, active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.housing_assignments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  unit_id uuid not null references public.housing_units(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  from_date date not null, to_date date,
  created_at timestamptz not null default now(),
  check (to_date is null or to_date >= from_date)
);
create index if not exists housing_units_company_id_fk on public.housing_units(company_id);
create index if not exists housing_assignments_company_id_fk on public.housing_assignments(company_id);
create index if not exists housing_assignments_unit_id_fk on public.housing_assignments(unit_id);
create index if not exists housing_assignments_employee_id_fk on public.housing_assignments(employee_id);
alter table public.housing_units enable row level security;
alter table public.housing_assignments enable row level security;
drop policy if exists hu_rw on public.housing_units;
create policy hu_rw on public.housing_units for all using (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp'))
  with check (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp'));
drop policy if exists ha_rw on public.housing_assignments;
create policy ha_rw on public.housing_assignments for all using (public.emp_branch_ok(company_id, employee_id) and (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp')))
  with check ((public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp'))
    and exists(select 1 from public.housing_units u where u.id = unit_id and u.company_id = housing_assignments.company_id)
    and exists(select 1 from public.employees e where e.id = employee_id and e.company_id = housing_assignments.company_id));
revoke all on public.housing_units, public.housing_assignments from anon;
grant select, insert, update, delete on public.housing_units, public.housing_assignments to authenticated;
-- a bed for one person at a time, and never more people than beds
create or replace function public.housing_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare b int;
begin
  if exists(select 1 from public.housing_assignments a where a.employee_id = new.employee_id and a.id <> new.id
            and daterange(a.from_date, a.to_date, '[]') && daterange(new.from_date, new.to_date, '[]')) then raise exception 'الموظف مسكّن في سكن آخر في نفس الفترة'; end if;
  select beds into b from public.housing_units where id = new.unit_id;
  if (select count(*) from public.housing_assignments a where a.unit_id = new.unit_id and a.id <> new.id
       and daterange(a.from_date, a.to_date, '[]') && daterange(new.from_date, new.to_date, '[]')) >= b then raise exception 'السكن ممتلئ (% سرير)', b; end if;
  return new;
end $$;
revoke all on function public.housing_guard() from public, anon, authenticated;
drop trigger if exists housing_assign_guard on public.housing_assignments;
create trigger housing_assign_guard before insert or update on public.housing_assignments for each row execute function public.housing_guard();

-- files in project documents count toward the company's storage (0127/0161)
create or replace function public.company_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(size), 0)::bigint from (select company_id, size from public.request_attachments union all select company_id, size from public.travel_files union all select company_id, size from public.candidate_files union all select company_id, size from public.contract_files union all select company_id, size from public.document_files union all select company_id, size from public.custody_files union all select company_id, size from public.company_document_files union all select company_id, size from public.vehicle_files union all select company_id, size from public.purchase_bill_files union all select company_id, size from public.supplier_inbox_files union all select company_id, size from public.agreement_files union all select company_id, size from public.archive_docs union all select company_id, size from public.project_docs) f where f.company_id = p_company
$$;
revoke all on function public.company_files_bytes(uuid) from public, anon, authenticated;

revoke all on function public.sc_save(uuid, jsonb), public.sc_claim_save(uuid, date, numeric, text), public.sc_claim_approve(uuid, text), public.sc_retention_release(uuid),
  public.mr_decide(uuid, boolean, uuid, text), public.project_equipment_post(uuid, date), public.project_template_save(uuid, text), public.project_template_apply(uuid, uuid) from public, anon;
grant execute on function public.sc_save(uuid, jsonb), public.sc_claim_save(uuid, date, numeric, text), public.sc_claim_approve(uuid, text), public.sc_retention_release(uuid),
  public.mr_decide(uuid, boolean, uuid, text), public.project_equipment_post(uuid, date), public.project_template_save(uuid, text), public.project_template_apply(uuid, uuid) to authenticated;
notify pgrst, 'reload schema';
