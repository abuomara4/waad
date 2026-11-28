-- 0164 operations batch (owner's list of free features): stock demand forecast, consignment stock at customers,
-- preventive maintenance plans, and quality inspection on receipts / production.

-- ---------------- 15. stock demand forecast: monthly quantities sold per item, trend, cover and a suggested order ----------------
create or replace function public.stock_demand(p_company uuid, p_months int, p_cover numeric) returns table(item_id uuid, code text, name text, unit text, monthly numeric[], avg_month numeric, next_month numeric,
  on_hand numeric, cover_months numeric, suggest numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare m0 date := date_trunc('month', public.riyadh_today())::date; k int := least(greatest(coalesce(p_months, 6), 3), 24); cv numeric := greatest(coalesce(p_cover, 1), 0.25);
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with s as (select i.id, i.code, i.name, i.unit, i.reorder_level,
               array(select coalesce((select -sum(m.qty) from public.stock_moves m where m.item_id = i.id and m.source in ('sale','return') and m.date >= g and m.date < g + interval '1 month'), 0)
                       from generate_series(m0 - make_interval(months => k), m0 - interval '1 month', interval '1 month') g order by g) mo,
               (select coalesce(sum(m.qty), 0) from public.stock_moves m where m.item_id = i.id) oh
               from public.items i where i.company_id = p_company and i.type = 'stock' and i.active)
  select s.id, s.code, s.name, s.unit, s.mo, round((select avg(x) from unnest(s.mo) x), 2), (public.forecast_linear(s.mo, 1))[1], s.oh,
         case when (select avg(x) from unnest(s.mo) x) > 0 then round(s.oh / (select avg(x) from unnest(s.mo) x), 1) end,
         greatest(ceil((public.forecast_linear(s.mo, 1))[1] * cv + coalesce(s.reorder_level, 0) - s.oh), 0)
    from s where (select sum(x) from unnest(s.mo) x) > 0 or s.oh > 0
   order by 10 desc, 2;
end $$;

-- ---------------- 16. consignment: stock kept at a customer's site stays ours until the customer reports what was sold ----------------
alter table public.warehouses add column if not exists consignee_id uuid references public.parties(id) on delete set null;
create index if not exists warehouses_consignee on public.warehouses(consignee_id);
create or replace function public.consign_set(p_wh uuid, p_party uuid) returns void
language plpgsql security definer set search_path = public as $$
declare w public.warehouses;
begin
  select * into w from public.warehouses where id = p_wh;
  if not found then raise exception 'المستودع غير موجود' using errcode = 'P0002'; end if;
  perform public.require_fin(w.company_id, 'stock');
  if p_party is not null and not exists(select 1 from public.parties where id = p_party and company_id = w.company_id and kind = 'customer') then raise exception 'العميل غير موجود' using errcode = 'P0002'; end if;
  if w.is_default and p_party is not null then raise exception 'المستودع الرئيسي لا يكون مستودع أمانة' using errcode = '22023'; end if;
  update public.warehouses set consignee_id = p_party where id = p_wh;
end $$;
create or replace function public.consign_stock(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('wh', w.id, 'code', w.code, 'name', w.name, 'party', w.consignee_id, 'customer', p.name,
      'items', coalesce((select jsonb_agg(jsonb_build_object('item', i.id, 'code', i.code, 'name', i.name, 'qty', x.q, 'cost', round(x.q * coalesce((public.stock_state(i.id)).avg_cost, 0), 2), 'price', i.sale_price) order by i.code)
                 from (select m.item_id, sum(m.qty) q from public.stock_moves m where m.warehouse_id = w.id group by m.item_id having sum(m.qty) > 0) x join public.items i on i.id = x.item_id), '[]'),
      'sold_90', coalesce((select sum(s.subtotal) from public.sales_invoices s where s.warehouse_id = w.id and s.status = 'posted' and s.date > public.riyadh_today() - 90), 0)) order by p.name)
    from public.warehouses w join public.parties p on p.id = w.consignee_id where w.company_id = p_company and public.branch_ok(w.company_id, w.branch_id)), '[]');
end $$;
-- the customer reports what he sold: a normal sales invoice to him, out of his consignment warehouse
create or replace function public.consign_settle(p_wh uuid, p_lines jsonb, p_date date) returns uuid
language plpgsql security definer set search_path = public as $$
declare w public.warehouses;
begin
  select * into w from public.warehouses where id = p_wh;
  if not found or w.consignee_id is null then raise exception 'ليس مستودع أمانة' using errcode = 'P0002'; end if;
  perform public.require_fin(w.company_id, 'sales');
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then raise exception 'اكتب الكميات المباعة' using errcode = '22023'; end if;
  return public.post_sales_invoice_wh(w.company_id, jsonb_build_object('party', w.consignee_id, 'warehouse', w.id, 'date', coalesce(p_date, public.riyadh_today()), 'note', 'تسوية بضاعة أمانة — ' || w.name, 'lines', p_lines));
end $$;

-- ---------------- 17. preventive maintenance: a plan per asset, vehicle or piece of equipment, every N days, done logs ----------------
create table if not exists public.maint_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 120),
  asset_id uuid references public.fixed_assets(id) on delete cascade,
  vehicle_id uuid references public.vehicles(id) on delete cascade,
  equipment text check (equipment is null or length(equipment) <= 120),
  every_days int not null check (every_days between 1 and 3650),
  next_due date not null,
  assignee_id uuid references public.employees(id) on delete set null,
  checklist jsonb not null default '[]' check (jsonb_typeof(checklist) = 'array' and jsonb_array_length(checklist) <= 30),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check (num_nonnulls(asset_id, vehicle_id, equipment) = 1)
);
create index if not exists maint_plans_co on public.maint_plans(company_id, active, next_due);
create index if not exists maint_plans_asset on public.maint_plans(asset_id);
create index if not exists maint_plans_vehicle on public.maint_plans(vehicle_id);
create index if not exists maint_plans_assignee on public.maint_plans(assignee_id);
create table if not exists public.maint_logs (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.maint_plans(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  done_on date not null, done_by uuid default auth.uid(),
  cost numeric(12,2) not null default 0 check (cost >= 0),
  checks jsonb not null default '[]', note text check (note is null or length(note) <= 500),
  created_at timestamptz not null default now()
);
create index if not exists maint_logs_plan on public.maint_logs(plan_id, done_on);
create index if not exists maint_logs_co on public.maint_logs(company_id);
alter table public.maint_plans enable row level security;
alter table public.maint_logs enable row level security;
revoke all on public.maint_plans, public.maint_logs from anon;
grant select on public.maint_plans, public.maint_logs to authenticated;
create or replace function public.maint_can(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','finance','hr']) or public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'je'), false) $$;
drop policy if exists mp_read on public.maint_plans;
create policy mp_read on public.maint_plans for select using (public.maint_can(company_id) or coalesce(assignee_id = public.my_employee(company_id), false));
drop policy if exists ml_read on public.maint_logs;
create policy ml_read on public.maint_logs for select using (exists(select 1 from public.maint_plans p where p.id = plan_id));
create or replace function public.maint_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; a uuid := nullif(p->>'asset', '')::uuid; ve uuid := nullif(p->>'vehicle', '')::uuid; eq text := nullif(btrim(coalesce(p->>'equipment', '')), ''); asg uuid := nullif(p->>'assignee', '')::uuid;
begin
  if not public.maint_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a is not null and not exists(select 1 from public.fixed_assets where id = a and company_id = p_company) then raise exception 'الأصل غير موجود' using errcode = 'P0002'; end if;
  if ve is not null and not exists(select 1 from public.vehicles where id = ve and company_id = p_company) then raise exception 'السيارة غير موجودة' using errcode = 'P0002'; end if;
  if asg is not null and not exists(select 1 from public.employees where id = asg and company_id = p_company) then raise exception 'الموظف غير موجود' using errcode = 'P0002'; end if;
  if num_nonnulls(a, ve, eq) <> 1 then raise exception 'اختر أصلا أو سيارة أو اكتب اسم المعدّة' using errcode = '22023'; end if;
  if v is null then
    insert into public.maint_plans(company_id, title, asset_id, vehicle_id, equipment, every_days, next_due, assignee_id, checklist, active)
      values (p_company, btrim(p->>'title'), a, ve, eq, (p->>'every')::int, (p->>'next')::date, asg, coalesce(p->'checklist', '[]'), coalesce((p->>'active')::boolean, true)) returning id into v;
  else
    update public.maint_plans set title = btrim(p->>'title'), asset_id = a, vehicle_id = ve, equipment = eq, every_days = (p->>'every')::int, next_due = (p->>'next')::date, assignee_id = asg,
      checklist = coalesce(p->'checklist', '[]'), active = coalesce((p->>'active')::boolean, true) where id = v and company_id = p_company;
    if not found then raise exception 'الخطة غير موجودة' using errcode = 'P0002'; end if;
  end if;
  return v;
end $$;
-- done: a log, and the next due date moves from the day it was done
create or replace function public.maint_done(p_plan uuid, p_date date, p_cost numeric, p_checks jsonb, p_note text) returns date
language plpgsql security definer set search_path = public as $$
declare mp public.maint_plans; d date := coalesce(p_date, public.riyadh_today());
begin
  select * into mp from public.maint_plans where id = p_plan for update;
  if not found then raise exception 'الخطة غير موجودة' using errcode = 'P0002'; end if;
  if not (public.maint_can(mp.company_id) or coalesce(mp.assignee_id = public.my_employee(mp.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d > public.riyadh_today() then raise exception 'لا يُسجل تنفيذ بتاريخ قادم' using errcode = '22023'; end if;
  insert into public.maint_logs(plan_id, company_id, done_on, cost, checks, note) values (p_plan, mp.company_id, d, coalesce(p_cost, 0), coalesce(p_checks, '[]'), nullif(btrim(coalesce(p_note, '')), ''));
  update public.maint_plans set next_due = d + every_days where id = p_plan;
  return d + mp.every_days;
end $$;
create or replace function public.maint_due(p_company uuid) returns table(id uuid, title text, next_due date, overdue boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.title, p.next_due, p.next_due < public.riyadh_today() from public.maint_plans p
   where p.company_id = p_company and p.active and p.next_due <= public.riyadh_today() + 7
     and (public.maint_can(p_company) or coalesce(p.assignee_id = public.my_employee(p_company), false)) order by p.next_due
$$;

-- ---------------- 18. quality inspection: a checklist template, an inspection on a receipt / production order / delivery, pass rate per supplier ----------------
create table if not exists public.qc_templates (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  checks jsonb not null check (jsonb_typeof(checks) = 'array' and jsonb_array_length(checks) between 1 and 40),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists qc_templates_co on public.qc_templates(company_id);
create table if not exists public.qc_inspections (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  ref_kind text not null check (ref_kind in ('receipt','production','delivery','other')),
  ref_id uuid, ref_label text check (ref_label is null or length(ref_label) <= 120),
  party_id uuid references public.parties(id) on delete set null,
  item_id uuid references public.items(id) on delete set null,
  template_id uuid references public.qc_templates(id) on delete set null,
  results jsonb not null check (jsonb_typeof(results) = 'array'),
  qty_checked numeric(14,3) not null default 0 check (qty_checked >= 0),
  qty_rejected numeric(14,3) not null default 0 check (qty_rejected >= 0 and qty_rejected <= qty_checked),
  status text not null check (status in ('pass','partial','fail')),
  note text check (note is null or length(note) <= 1000),
  inspector uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists qc_insp_co on public.qc_inspections(company_id, created_at);
create index if not exists qc_insp_party on public.qc_inspections(party_id);
create index if not exists qc_insp_item on public.qc_inspections(item_id);
create index if not exists qc_insp_tpl on public.qc_inspections(template_id);
alter table public.qc_templates enable row level security;
alter table public.qc_inspections enable row level security;
revoke all on public.qc_templates, public.qc_inspections from anon;
grant select on public.qc_templates, public.qc_inspections to authenticated;
drop policy if exists qct_read on public.qc_templates;
create policy qct_read on public.qc_templates for select using (public.fin_can(company_id, 'stock') or public.fin_can(company_id, 'purch'));
drop policy if exists qci_read on public.qc_inspections;
create policy qci_read on public.qc_inspections for select using (public.fin_can(company_id, 'stock') or public.fin_can(company_id, 'purch'));
create or replace function public.qc_template_save(p_company uuid, p_id uuid, p_name text, p_checks jsonb, p_active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id;
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if v is null then insert into public.qc_templates(company_id, name, checks, active) values (p_company, btrim(p_name), p_checks, coalesce(p_active, true)) returning id into v;
  else update public.qc_templates set name = btrim(p_name), checks = p_checks, active = coalesce(p_active, true) where id = v and company_id = p_company;
    if not found then raise exception 'النموذج غير موجود' using errcode = 'P0002'; end if; end if;
  return v;
end $$;
-- p: {kind, ref, label, item, template, results: [{check, ok, note}], checked, rejected, note}; the party comes from the receipt / delivery
create or replace function public.qc_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; k text := p->>'kind'; ref uuid := nullif(p->>'ref', '')::uuid; pty uuid; res jsonb := coalesce(p->'results', '[]'); bad int; chk numeric := coalesce(nullif(p->>'checked', '')::numeric, 0); rej numeric := coalesce(nullif(p->>'rejected', '')::numeric, 0); st text;
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k not in ('receipt','production','delivery','other') then raise exception 'نوع غير صحيح' using errcode = '22023'; end if;
  if jsonb_typeof(res) <> 'array' or jsonb_array_length(res) = 0 then raise exception 'سجّل نتيجة كل بند' using errcode = '22023'; end if;
  if rej > chk then raise exception 'المرفوض أكبر من المفحوص' using errcode = '22023'; end if;
  if k = 'receipt' and ref is not null then select party_id into pty from public.goods_receipts where id = ref and company_id = p_company; if not found then raise exception 'الاستلام غير موجود' using errcode = 'P0002'; end if;
  elsif k = 'delivery' and ref is not null then select party_id into pty from public.delivery_notes where id = ref and company_id = p_company; if not found then raise exception 'التسليم غير موجود' using errcode = 'P0002'; end if;
  elsif k = 'production' and ref is not null then if not exists(select 1 from public.production_orders where id = ref and company_id = p_company) then raise exception 'أمر الإنتاج غير موجود' using errcode = 'P0002'; end if; end if;
  if nullif(p->>'item', '') is not null and not exists(select 1 from public.items where id = (p->>'item')::uuid and company_id = p_company) then raise exception 'الصنف غير موجود' using errcode = 'P0002'; end if;
  if nullif(p->>'template', '') is not null and not exists(select 1 from public.qc_templates where id = (p->>'template')::uuid and company_id = p_company) then raise exception 'النموذج غير موجود' using errcode = 'P0002'; end if;
  select count(*) into bad from jsonb_array_elements(res) x where not coalesce((x->>'ok')::boolean, false);
  st := case when bad = 0 and rej = 0 then 'pass' when chk > 0 and rej < chk then 'partial' when bad < jsonb_array_length(res) and rej = 0 then 'partial' else 'fail' end;
  insert into public.qc_inspections(company_id, no, ref_kind, ref_id, ref_label, party_id, item_id, template_id, results, qty_checked, qty_rejected, status, note)
    values (p_company, public.next_doc_no(p_company, 'QC'), k, ref, nullif(btrim(coalesce(p->>'label', '')), ''), pty, nullif(p->>'item', '')::uuid, nullif(p->>'template', '')::uuid, res, chk, rej, st, nullif(btrim(coalesce(p->>'note', '')), ''))
    returning id into v;
  return v;
end $$;
create or replace function public.qc_supplier_stats(p_company uuid, p_from date, p_to date) returns table(party_id uuid, name text, inspections bigint, passed bigint, pass_pct numeric, checked numeric, rejected numeric, reject_pct numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select q.party_id, p.name, count(*), count(*) filter (where q.status = 'pass'), round(100.0 * count(*) filter (where q.status = 'pass') / count(*), 1),
      sum(q.qty_checked), sum(q.qty_rejected), case when sum(q.qty_checked) > 0 then round(100 * sum(q.qty_rejected) / sum(q.qty_checked), 1) end
    from public.qc_inspections q join public.parties p on p.id = q.party_id
   where q.company_id = p_company and q.ref_kind = 'receipt' and q.created_at::date between p_from and p_to group by q.party_id, p.name order by 5, 2;
end $$;

-- ---------------- grants ----------------
revoke all on function public.stock_demand(uuid, int, numeric), public.consign_set(uuid, uuid), public.consign_stock(uuid), public.consign_settle(uuid, jsonb, date),
  public.maint_save(uuid, uuid, jsonb), public.maint_done(uuid, date, numeric, jsonb, text), public.maint_due(uuid),
  public.qc_template_save(uuid, uuid, text, jsonb, boolean), public.qc_save(uuid, jsonb), public.qc_supplier_stats(uuid, date, date) from public, anon;
grant execute on function public.stock_demand(uuid, int, numeric), public.consign_set(uuid, uuid), public.consign_stock(uuid), public.consign_settle(uuid, jsonb, date),
  public.maint_save(uuid, uuid, jsonb), public.maint_done(uuid, date, numeric, jsonb, text), public.maint_due(uuid),
  public.qc_template_save(uuid, uuid, text, jsonb, boolean), public.qc_save(uuid, jsonb), public.qc_supplier_stats(uuid, date, date) to authenticated;
revoke all on function public.maint_can(uuid) from public, anon;
grant execute on function public.maint_can(uuid) to authenticated;   -- used by the maint_plans policy
notify pgrst, 'reload schema';
