-- 0379: what round 3 of the trial company found in stores, gate, safety, camps, letters and the figures (findings I)
--   the storekeeper sees what each warehouse holds and, like the guard, the name of whoever asks; a request for supplies rings the one who issues
--   failed safety rounds and work injuries are told in the bell and named in the period report
--   a sale of goods out of a branch's warehouse belongs to that branch when its seller has none; older ones are pointed at on the branches page
--   one rule for who is at work and who has left (at_work, staff_left, staff_figures), one for papers about to end (papers_due), one for the age of a debt
--   nothing is deleted and no posted entry changes

create or replace function public.c79_patch(p_fn text, p_from text, p_to text, p_n int default 1) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_to in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> p_n then raise exception 'c79_patch: % has the text % times (expected %)', p_fn, n, p_n; end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.c79_patch(text, text, text, int) from public, anon, authenticated;
-- «hire_date <= D and (end_date is null or end_date >= D)», written out in p_n places of a function, becomes at_work(hire_date, end_date, D)
create or replace function public.c79_at_work(p_fn text, p_n int) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int; re text := '((?:[a-z_0-9]+\.)?)hire_date <= (least\(p_to, public\.riyadh_today\(\)\)|(?:public\.)?[a-z_0-9.]+(?:\(\)|\([a-z_0-9, ]+\))?) and \(\1end_date is null or \1end_date >= \2\)';
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o); n := (select count(*) from regexp_matches(d, re, 'g'));
  if n = 0 and position('public.at_work(' in d) > 0 then return; end if;   -- already patched
  if n <> p_n then raise exception 'c79_at_work: % has it % times (expected %)', p_fn, n, p_n; end if;
  execute regexp_replace(d, re, 'public.at_work(\1hire_date, \1end_date, \2)', 'g');
end $$;
revoke all on function public.c79_at_work(text, int) from public, anon, authenticated;

-- ---------- I1: what each warehouse holds; a refusal names the item ----------
select public.c79_patch('site_requests', '''issued'', coalesce((l.x->>''issued'')::numeric, 0),', '''issued'', coalesce((l.x->>''issued'')::numeric, 0),
            ''wh'', (select coalesce(jsonb_object_agg(z.w, z.q), ''{}'') from (select s.warehouse_id w, sum(s.qty) q from public.stock_moves s join public.warehouses w on w.id = s.warehouse_id where s.item_id = i.id
                        and (p_company in (select public.unscoped_cos()) or w.branch_id is null or w.branch_id in (select public.scoped_branch_ids())) group by 1 having sum(s.qty) <> 0) z),');
select public.c79_patch('stock_issue_project', 'raise exception ''الكمية أكبر من الرصيد المتوفر في المستودع (%)'', public.wh_qty(it.id, w);', 'raise exception ''الكمية أكبر من الرصيد المتوفر في المستودع (%) من «%»'', trim_scale(public.wh_qty(it.id, w)), it.name;');

-- ---------- I3, I15: the name, and nothing else, of whoever asks for a material pass or for supplies, to whoever handles it ----------
create or replace function public.asker_names(p_company uuid) returns table(id uuid, full_name text, full_name_en text) language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare g boolean; s boolean; whole boolean;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  g := p_company in (select public.sec_cos()); s := coalesce(public.fin_can(p_company, 'stock'), false); whole := p_company in (select public.unscoped_cos());
  if not (g or s) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select e.id, e.full_name, e.full_name_en from public.employees e where e.company_id = p_company and e.id in (
    select m.requester_emp from public.material_passes m where g and m.company_id = p_company and (m.branch_id is null or whole or m.branch_id in (select public.scoped_branch_ids()))
    union select r.employee_id from public.supply_reqs r where s and r.company_id = p_company and (whole or r.employee_id in (select public.scoped_people()) or r.warehouse_id in (select public.scoped_wh_ids())));
end $$;
revoke all on function public.asker_names(uuid) from public, anon;
grant execute on function public.asker_names(uuid) to authenticated;

-- ---------- I5, I12: safety rounds ----------
-- each list at each branch the caller sees, with its last round: the page and the bell read the same rows
create or replace function public.safety_insp_rows(p_company uuid) returns table(id uuid, name text, freq text, branch_id uuid, last date, open_n bigint, due date) language sql stable security definer set search_path = public set timezone = 'Asia/Riyadh' as $$
  with sc as materialized (select p_company in (select public.unscoped_cos()) whole),
    mine as materialized (select br.id from public.branches br where br.company_id = p_company and ((select whole from sc) or br.id in (select public.scoped_branch_ids()))),
    l as materialized (select s.checklist_id c, s.branch_id b, max(s.done_on) d, count(*) filter (where s.status = 'open') o from public.safety_inspections s where s.company_id = p_company group by 1, 2)
  select c.id, c.name, c.freq, bx.b, l.d, coalesce(l.o, 0), public.safety_next_due(c.freq, l.d, c.created_at::date)
    from public.safety_checklists c
    cross join lateral (select c.branch_id b where c.branch_id is not null and ((select whole from sc) or c.branch_id in (select m.id from mine m))
                        union all select m.id from mine m where c.branch_id is null
                        union all select null::uuid where c.branch_id is null and (select whole from sc) and not exists(select 1 from public.branches br where br.company_id = p_company)) bx
    left join l on l.c = c.id and coalesce(l.b, '00000000-0000-0000-0000-000000000000') = coalesce(bx.b, '00000000-0000-0000-0000-000000000000')
   where c.company_id = p_company and c.active $$;
revoke all on function public.safety_insp_rows(uuid) from public, anon, authenticated;
create or replace function public.safety_insp_due(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public set timezone = 'Asia/Riyadh' as $$
begin
  if not coalesce(public.safety_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'freq', x.freq, 'branch_id', x.branch_id, 'last', x.last, 'open', x.open_n, 'due', x.due, 'late', coalesce(x.due < public.riyadh_today(), false))
      order by x.due nulls last, x.name) from public.safety_insp_rows(p_company) x), '[]'::jsonb);
end $$;
-- what waits after the rounds: violations still open, those past their date, and lists whose round is due (the page counts the same)
create or replace function public.safety_rounds(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('n', count(*), 'late', count(*) filter (where s.action_due < public.riyadh_today()),
      'due', (select count(*) from public.safety_insp_rows(p_company) d where d.due < public.riyadh_today()))
    from public.safety_inspections s where s.company_id = p_company and s.status = 'open' and (p_company in (select public.unscoped_cos()) or s.branch_id in (select public.scoped_branch_ids())) $$;
revoke all on function public.safety_rounds(uuid) from public, anon, authenticated;
select public.c79_patch('waited_bell', 'then r := r || jsonb_build_object(''safety'', public.safety_due(p_company)); end if;', 'then r := r || jsonb_build_object(''safety'', public.safety_due(p_company), ''rounds'', public.safety_rounds(p_company)); end if;
  -- supplies somebody asked for: whoever issues them; and what became of my own request
  if stock then r := r || jsonb_build_object(''sr'', (select jsonb_build_object(''n'', count(*)) from public.supply_reqs q where q.company_id = p_company and q.status = ''submitted'' and q.requester is distinct from me
      and (whole or q.employee_id is null or q.employee_id in (select public.scoped_people()) or q.warehouse_id in (select public.scoped_wh_ids())))); end if;
  r := r || jsonb_build_object(''sr_done'', (select coalesce(jsonb_agg(jsonb_build_object(''no'', z.no, ''ok'', z.status = ''issued'', ''at'', z.decided_at)), ''[]'') from (select q.no, q.status, q.decided_at from public.supply_reqs q
      where q.requester = me and q.company_id = p_company and q.status in (''issued'', ''rejected'') and q.decided_at > wk and q.decided_by is distinct from me order by q.decided_at desc limit 5) z));
  -- a key or card I hold past its return date
  if emp is not null then r := r || jsonb_build_object(''keys'', (select count(*) from public.key_issues k where k.employee_id = emp and k.company_id = p_company and k.returned_at is null and k.due < td)); end if;
  -- the lease of a workers'' housing unit about to end
  if coalesce(public.has_role(p_company, array[''owner'',''admin'',''hr'']), false) then r := r || jsonb_build_object(''housing'', (select jsonb_build_object(''n'', count(*), ''late'', count(*) filter (where u.contract_end < td)) from public.housing_units u
      where u.company_id = p_company and u.active and u.contract_end <= td + 30)); end if;');
-- I2: a request closed short is not «issued»
select public.c79_patch('waited_bell', '''st'', m.status, ''project'', m.project_id,', '''st'', case when m.status = ''issued'' and exists(select 1 from jsonb_array_elements(m.lines) x where (x->>''qty'')::numeric > coalesce((x->>''issued'')::numeric, (x->>''qty'')::numeric)) then ''short'' else m.status end, ''project'', m.project_id,');
create index if not exists supply_reqs_open on public.supply_reqs(company_id) where status = 'submitted';
create index if not exists supply_reqs_requester on public.supply_reqs(requester);
create index if not exists safety_insp_open on public.safety_inspections(company_id) where status = 'open';
create index if not exists key_issues_out on public.key_issues(employee_id) where returned_at is null;
-- the period report: what happened, and what is still owed
select public.c79_patch('owner_report_x', '''penalties_open'',', '''injuries'', (select count(*) from public.safety_incidents s where s.company_id = p_company and s.kind in (''injury'',''illness'') and s.occurred_on >= p_a and s.occurred_on < p_b),
      ''lost_days'', (select coalesce(sum(s.days_lost), 0) from public.safety_incidents s where s.company_id = p_company and s.occurred_on >= p_a and s.occurred_on < p_b),
      ''injury_gosi'', (select count(*) from public.safety_incidents s where s.company_id = p_company and s.kind in (''injury'',''illness'') and s.severity <> ''first_aid'' and s.gosi_reported_on is null),
      ''safety_late'', (select count(*) from public.safety_incidents s where s.company_id = p_company and s.status = ''open'' and s.action_due < t) + (select count(*) from public.safety_inspections s where s.company_id = p_company and s.status = ''open'' and s.action_due < t),
      ''rounds_open'', (select count(*) from public.safety_inspections s where s.company_id = p_company and s.status = ''open''),
      ''penalties_open'',');

-- ---------- I11: goods sold out of a branch's warehouse ----------
-- The seller's own branch decides, as since 0272 (a branch may sell from the central store). A seller without one: the branch of the warehouse the goods
-- leave. A bill of services only has no warehouse to follow and stays with the company, as before.
select public.c79_patch('post_sales_invoice', 'insert into public.sales_invoices(company_id, no, date, due_date, party_id,', 'perform set_config(''waad.sale_goods'', case when exists(select 1 from jsonb_array_elements(p_doc->''lines'') x join public.items i on i.id = (x->>''item'')::uuid and i.type = ''stock'') then txid_current()::text else '''' end, true);
  insert into public.sales_invoices(company_id, no, date, due_date, party_id,');
select public.c79_patch('post_sales_invoice', 'returning id, warehouse_id into iid, wid;', 'returning id, warehouse_id into iid, wid;
  perform set_config(''waad.sale_goods'', '''', true);');
select public.c79_patch('doc_wh', 'new.warehouse_id := coalesce(new.warehouse_id, public.wh_default(new.company_id));
  end if;', 'new.warehouse_id := coalesce(new.warehouse_id, public.wh_default(new.company_id));
  end if;
  if tg_table_name = ''sales_invoices'' then
    if new.branch_id is null and coalesce(current_setting(''waad.sale_goods'', true), '''') = txid_current()::text and split_part(coalesce(current_setting(''waad.doc_branch'', true), ''''), '':'', 1) <> txid_current()::text then
      select x.branch_id into new.branch_id from public.warehouses x where x.id = new.warehouse_id;
      if new.branch_id is not null and new.cost_center_id is null then select b.cost_center_id into new.cost_center_id from public.branches b where b.id = new.branch_id; end if;
    end if;
  end if;');
-- An order, its quote and a debit note already say whose sale it is: the invoice follows them, not the warehouse and not who typed it. (A credit note, a
-- payment and a delivery hang on their invoice or order; a recurring invoice names no branch: its issuer's, else the warehouse's.)
select public.c79_patch('order_invoice', 'iid := public.post_sales_invoice(o.company_id,', 'if o.branch_id is not null then perform set_config(''waad.doc_branch'', txid_current()::text || '':'' || o.branch_id, true); end if;   -- 0379
  iid := public.post_sales_invoice(o.company_id,');
select public.c79_patch('order_invoice', 'perform set_config(''waad.fx_doc'', '''', true);
  update public.sales_invoice_lines il', 'perform set_config(''waad.fx_doc'', '''', true); perform set_config(''waad.doc_branch'', '''', true);
  update public.sales_invoice_lines il');
select public.c79_patch('post_debit_note', 'iid := public.post_sales_invoice_sn(', 'perform set_config(''waad.doc_branch'', txid_current()::text || '':'' || coalesce(r.branch_id::text, ''''), true);   -- 0379
  iid := public.post_sales_invoice_sn(');
select public.c79_patch('post_debit_note', 'update public.sales_invoices set doc_type = ''debit''', 'perform set_config(''waad.doc_branch'', '''', true);
  update public.sales_invoices set doc_type = ''debit''');
do $$ declare f text; begin
  foreach f in array array['quote_to_order','quote_convert'] loop
    perform public.c79_patch(f, 'currency, fx_rate, fx_total)
  values (', 'currency, fx_rate, fx_total, branch_id)
  values (');
    perform public.c79_patch(f, 'o.currency, o.fx_rate, o.fx_total)', 'o.currency, o.fx_rate, o.fx_total, o.branch_id)');
  end loop; end $$;
-- Bills issued before today keep their (missing) branch: their payments, notes, tax records and filed periods hang on them. The branches page says how
-- much of «no branch» left a branch's warehouse
create or replace function public.branch_goods_unassigned(p_company uuid, p_from date, p_to date) returns table(branch_id uuid, n bigint, total numeric) language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_fin(p_company, 'reports');
  if p_company not in (select public.unscoped_cos()) then return; end if;   -- «no branch» is not shown to whoever sees some branches only
  return query select w.branch_id, count(*), sum(s.total + s.adv_net + s.adv_vat) from public.sales_invoices s join public.warehouses w on w.id = s.warehouse_id
    where s.company_id = p_company and s.status = 'posted' and not s.is_opening and not s.no_rev and s.branch_id is null and w.branch_id is not null and s.date between p_from and p_to
      and exists(select 1 from public.stock_moves m where m.source_id = s.id and m.source = 'sale') group by w.branch_id;
end $$;
revoke all on function public.branch_goods_unassigned(uuid, date, date) from public, anon;
grant execute on function public.branch_goods_unassigned(uuid, date, date) to authenticated;

-- ---------- S2: who works on a day, who has left ----------
-- At work on a day: started by then and not gone; the last day is still a working day. A day that has not come yet is counted as today, and nobody has left
-- before his last day is over. (Plain SQL without a setting of its own, so the planner opens it; written in full names.)
create or replace function public.at_work(p_hire date, p_end date, p_day date) returns boolean language sql stable as $$
  select p_hire <= least(p_day, public.riyadh_today()) and (p_end is null or p_end >= least(p_day, public.riyadh_today())) $$;
create or replace function public.staff_joined(p_hire date, p_from date, p_to date) returns boolean language sql stable as $$ select p_hire >= p_from and p_hire <= least(p_to, public.riyadh_today()) $$;
create or replace function public.staff_left(p_end date, p_from date, p_to date) returns boolean language sql stable as $$ select coalesce(p_end >= p_from and p_end <= least(p_to, public.riyadh_today() - 1), false) $$;
revoke all on function public.at_work(date, date, date) from public, anon;
grant execute on function public.at_work(date, date, date) to authenticated;   -- home_figures runs as its caller
revoke all on function public.staff_joined(date, date, date) from public, anon, authenticated;
revoke all on function public.staff_left(date, date, date) from public, anon, authenticated;
-- the figures of a period (0342): what hr_kpi_ref answers, for the reports and the watch list too, which have no role to ask
create or replace function public.staff_figures(p_company uuid, p_from date, p_to date, p_branches uuid[] default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare f date := p_from; t date := greatest(p_from, least(p_to, public.riyadh_today())); hs numeric; ns int; x record;
begin
  with e as materialized (select e.hire_date h, e.end_date z from public.employees e where e.company_id = p_company and (p_branches is null or coalesce(e.branch_id = any(p_branches), false))),
    d as (select f d union select (date_trunc('month', g) + interval '1 month - 1 day')::date from generate_series(f::timestamp, t::timestamp, interval '1 month') g union select t)
  select sum((select count(*) from e where e.h <= d.d and (e.z is null or e.z >= d.d))), count(*)   -- at_work, written out: no sample day is past today
    into hs, ns from d where d.d between f and t;
  select count(*) filter (where public.at_work(e.hire_date, e.end_date, f)) a, count(*) filter (where public.at_work(e.hire_date, e.end_date, t)) b, count(*) filter (where public.staff_left(e.end_date, f, t)) lv,
         count(*) filter (where public.staff_joined(e.hire_date, f, t)) jn, count(*) filter (where e.is_saudi and public.at_work(e.hire_date, e.end_date, t)) sa
    into x from public.employees e where e.company_id = p_company and (p_branches is null or coalesce(e.branch_id = any(p_branches), false));
  return jsonb_build_object('from', f, 'to', t, 'headcount', x.b, 'headcount_start', x.a, 'avg_headcount', case when ns > 0 then round(hs / ns, 1) else 0 end, 'samples', ns, 'leavers', x.lv, 'joiners', x.jn,
    'turnover', case when hs > 0 then round(x.lv / (hs / ns) * 100, 1) else 0 end, 'turnover_annual', case when hs > 0 then round(x.lv / (hs / ns) * 100 * 365.0 / (t - f + 1), 1) else 0 end,
    'saudi', x.sa, 'branches', p_branches is not null, 'def', 'v1');
end $$;
revoke all on function public.staff_figures(uuid, date, date, uuid[]) from public, anon, authenticated;
create or replace function public.hr_kpi_ref(p_company uuid, p_from date default null, p_to date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t date := coalesce(p_to, public.riyadh_today()); f date := coalesce(p_from, coalesce(p_to, public.riyadh_today()) - 364); r jsonb; sc uuid[]; nr jsonb; ru jsonb; os boolean; nit record;
begin
  -- the same readers as the HR dashboard (hr_dashboard: owner, admin, HR, finance) and whoever may read staff (hr_emp)
  if not (coalesce(public.has_role(p_company, array['owner','admin','hr','finance']), false) or coalesce(public.fin_can(p_company, 'hr_emp'), false)) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t < f or t - f > 1096 then raise exception 'حدد فترة لا تزيد على ثلاث سنوات'; end if;
  sc := public.branch_scope(p_company); r := public.staff_figures(p_company, f, t, sc); t := (r->>'to')::date;
  select c.nit_rules, public.hr4_nit_rule(c.nit_rules, t), c.nit_other_sponsor into nr, ru, os from public.companies c where c.id = p_company;   -- the rule once, not for every employee
  select coalesce(sum(public.hr4_nit_w(e.is_saudi, e.basic + e.housing, e.nit_cat, ru)), 0) w, coalesce(sum(public.hr4_nit_t(e.nit_cat, nr)), 0) tt into nit
    from public.employees e where e.company_id = p_company and public.at_work(e.hire_date, e.end_date, t) and (e.is_saudi or os or coalesce(e.sponsorship, '') not in ('other', 'ajeer', 'family'))
     and (sc is null or coalesce(e.branch_id = any(sc), false));
  return r || jsonb_build_object('nit_w', nit.w, 'nit_t', nit.tt, 'nit_pct', case when nit.tt > 0 then round(nit.w / nit.tt * 100, 1) end);
end $$;
-- every place that counts who is at work
select public.c79_at_work(v.f, v.n) from (values ('branch_summary', 1), ('group_summary_local', 1), ('company_analytics', 10), ('compliance_more', 1), ('dash_metric', 2), ('dash_metric_sys', 2), ('fac_overview', 1), ('group_hr_report', 1),
  ('home_figures', 1), ('hr_analytics_plus', 2), ('hr_dashboard', 2), ('hr_start', 1), ('it_dashboard', 1), ('kri_metric', 1), ('nit_now', 1), ('org_rows', 1), ('own_dept_figs', 1), ('owner_report', 3), ('owner_report_x', 1),
  ('swot_suggest', 1), ('year_review_core', 1)) v(f, n);
select public.c79_patch('hr_dashboard', 'hire_date <= (m + interval ''1 month - 1 day'')::date and (end_date is null or end_date > (m + interval ''1 month - 1 day'')::date)', 'public.at_work(hire_date, end_date, (m + interval ''1 month - 1 day'')::date)');
select public.c79_patch('monthly_report', 'e.hire_date < m.b and (e.end_date is null or e.end_date >= m.b)', 'public.at_work(e.hire_date, e.end_date, m.b - 1)');
select public.c79_patch('day_brief', 'company_id = p_company and end_date is null and', 'company_id = p_company and public.at_work(hire_date, end_date, public.riyadh_today()) and');
select public.c79_patch('expat_digest', 'not is_saudi and (end_date is null or end_date >= public.riyadh_today())', 'not is_saudi and public.at_work(hire_date, end_date, public.riyadh_today())');
select public.c79_patch('expat_overview', '''n'', count(*)) x from public.employees e
                where e.company_id = p_company and not e.is_saudi and (e.end_date is null or e.end_date >= t)', '''n'', count(*)) x from public.employees e
                where e.company_id = p_company and not e.is_saudi and public.at_work(e.hire_date, e.end_date, t)');
select public.c79_patch('expat_overview', 'count(*) n from public.employees e
                    where e.company_id = p_company and not e.is_saudi and (e.end_date is null or e.end_date >= t)', 'count(*) n from public.employees e
                    where e.company_id = p_company and not e.is_saudi and public.at_work(e.hire_date, e.end_date, t)');
select public.c79_patch('expat_overview', '''total'', (select count(*) from public.employees e where e.company_id = p_company and not e.is_saudi and (e.end_date is null or e.end_date >= t)', '''total'', (select count(*) from public.employees e where e.company_id = p_company and not e.is_saudi and public.at_work(e.hire_date, e.end_date, t)');
-- who joined and who left in a period
select public.c79_patch('company_analytics', 'e.end_date between p_from and p_to', 'public.staff_left(e.end_date, p_from, p_to)');
select public.c79_patch('company_analytics', ' end_date between p_from and p_to', ' public.staff_left(end_date, p_from, p_to)', 3);
select public.c79_patch('company_analytics', 'hire_date between p_from and p_to', 'public.staff_joined(hire_date, p_from, p_to)');
select public.c79_patch('company_analytics', '''turnover'', case when hc_now', '''turnover'', case when es is null then (public.staff_figures(p_company, p_from, p_to)->>''turnover'')::numeric when hc_now');
select public.c79_patch('hr_dashboard', 'filter (where hire_date between m and (m + interval ''1 month - 1 day'')::date)', 'filter (where public.staff_joined(hire_date, m, (m + interval ''1 month - 1 day'')::date))');
select public.c79_patch('hr_dashboard', 'filter (where end_date between m and (m + interval ''1 month - 1 day'')::date)', 'filter (where public.staff_left(end_date, m, (m + interval ''1 month - 1 day'')::date))');
select public.c79_patch('hr_dashboard', '''turnover'', case when avg_hc > 0 then round(leavers12 / (avg_hc / nm) * 100, 1) else 0 end', '''turnover'', (public.staff_figures(p_company, td - 364, td, sc)->>''turnover'')::numeric');
select public.c79_patch('hr_analytics_plus', 'e.end_date between ys and ye', 'public.staff_left(e.end_date, ys, ye)');
select public.c79_patch('hr_analytics_plus', 'x.end_date <= td)', 'x.end_date < td)');
select public.c79_patch('owner_report_x', '(select count(*) from public.employees where company_id = p_company and end_date between t - 365 and t) / live, 1) end', '(public.staff_figures(p_company, t - 364, t)->>''turnover'')::numeric / 100, 1) end');
select public.c79_patch('kri_metric', 'select count(*) filter (where end_date between td - 365 and td), count(*) filter (where hire_date <= td and (end_date is null or end_date > td)) into a, b
      from public.employees where company_id = p_company;
    return case when coalesce(b, 0) = 0 then 0 else round(100.0 * a / b, 2) end;', 'return (public.staff_figures(p_company, td - 364, td)->>''turnover'')::numeric;');
select public.c79_patch(f, 'e.hire_date between f and t', 'public.staff_joined(e.hire_date, f, t)') from unnest(array['dash_metric','dash_metric_sys']) f;
select public.c79_patch('year_review_core', 'e.hire_date between p_from and p_to', 'public.staff_joined(e.hire_date, p_from, p_to)');
do $$ declare v record; begin
  for v in select * from (values ('period_stats', 'w.a', 'w.b'), ('weekly_report', 'w.a', 'w.b'), ('monthly_report', 'm.a', 'm.b'), ('owner_report_d', 'p_a', 'p_b')) z(f, a, b) loop
    perform public.c79_patch(v.f, format('e.end_date >= %s and e.end_date < %s', v.a, v.b), format('public.staff_left(e.end_date, %s, %s - 1)', v.a, v.b));
    perform public.c79_patch(v.f, format('e.hire_date >= %s and e.hire_date < %s', v.a, v.b), format('public.staff_joined(e.hire_date, %s, %s - 1)', v.a, v.b));
  end loop;
  perform public.c79_patch('report_hr_sum', 'e.end_date >= p_a and e.end_date < p_b', 'public.staff_left(e.end_date, p_a, p_b - 1)', 2);
  perform public.c79_patch('report_hr_sum', 'e.hire_date >= p_a and e.hire_date < p_b', 'public.staff_joined(e.hire_date, p_a, p_b - 1)', 2);
end $$;

-- ---------- S1: papers that have ended or end within so many days ----------
-- The documents of whoever still works here (a renewed one is not asked for again) and the running fixed contracts. doc_alerts, the bell, the home page, the HR
-- screens, Rasheed and the reports count these rows
create or replace function public.papers_due(p_company uuid, p_within int) returns table(employee_id uuid, branch_id uuid, kind text, id uuid, label text, due date) language sql stable security definer set search_path = public as $$
  with act as (select e.id, e.branch_id from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today()))
  select act.id, act.branch_id, 'doc', d.id, d.doc_type, d.expiry_date from public.employee_documents d join act on act.id = d.employee_id
   where d.expiry_date <= public.riyadh_today() + p_within
     and not exists(select 1 from public.employee_documents n where n.employee_id = d.employee_id and n.doc_type = d.doc_type and n.doc_type <> 'other' and n.expiry_date > d.expiry_date)
  union all
  select act.id, act.branch_id, 'contract', c.id, 'contract', c.end_date from public.contracts c join act on act.id = c.employee_id
   where c.status = 'active' and c.contract_type = 'fixed' and c.end_date <= public.riyadh_today() + p_within $$;
revoke all on function public.papers_due(uuid, int) from public, anon, authenticated;
select public.c79_patch('doc_alerts', 'where d.expiry_date is not null and d.expiry_date <= td + p_within
      and not exists(select 1 from public.employee_documents n where n.employee_id = d.employee_id and n.doc_type = d.doc_type and n.doc_type <> ''other''
                     and n.expiry_date > d.expiry_date)', 'where d.id in (select z.id from public.papers_due(p_company, p_within) z where z.kind = ''doc'')');
select public.c79_patch('doc_alerts', 'where c.status = ''active'' and c.contract_type = ''fixed'' and c.end_date <= td + p_within', 'where c.id in (select z.id from public.papers_due(p_company, p_within) z where z.kind = ''contract'')');
select public.c79_patch('hr_dashboard', 'a.level in (''expired'',''d30'')', 'a.level in (''expired'',''d30'') and a.kind in (''doc'',''contract'')');
select public.c79_patch('hr_start', '(select count(*) from public.employee_documents x join act a on a.id = x.employee_id where x.expiry_date is not null and x.expiry_date <= d + 30)', '(select count(*) from public.papers_due(p_company, 30))');
select public.c79_patch('monthly_report', '(select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id, m
                 where e.company_id = p_company and e.end_date is null and d.expiry_date between m.t and m.t + 30)', '(select count(*) from public.papers_due(p_company, 30))');
select public.c79_patch('weekly_report', '(select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id, w
                 where e.company_id = p_company and e.end_date is null and d.expiry_date between w.t and w.t + 30)', '(select count(*) from public.papers_due(p_company, 30))');
select public.c79_patch('period_stats', '(select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id, w
                 where e.company_id = p_company and e.end_date is null and d.expiry_date between w.t and w.t + 30)', '(select count(*) from public.papers_due(p_company, 30) z where public.rb_ok(z.branch_id) and public.rd_ok(z.employee_id))');
select public.c79_patch('day_brief', 'select d.expiry_date < w.t x from public.employee_documents d join e on e.id = d.employee_id, w where d.expiry_date <= w.t + 30', 'select d.due < w.t x from public.papers_due(p_company, 30) d, w where public.rb_ok(d.branch_id) and public.rd_ok(d.employee_id)');
select public.c79_patch('report_hr_sum', 'select dc.doc_type, count(*) filter (where dc.expiry_date < t.d) x, count(*) filter (where dc.expiry_date between t.d and t.d + 14) a, count(*) filter (where dc.expiry_date > t.d + 14) b
               from public.employee_documents dc join e on e.id = dc.employee_id cross join t where e.end_date is null and dc.expiry_date <= t.d + 60 group by 1', 'select dc.label doc_type, count(*) filter (where dc.due < t.d) x, count(*) filter (where dc.due between t.d and t.d + 14) a, count(*) filter (where dc.due > t.d + 14) b
               from public.papers_due(p_company, 60) dc join e on e.id = dc.employee_id cross join t where dc.kind = ''doc'' group by 1');
select public.c79_patch('owner_report_d', '''type'', d.doc_type, ''expiry'', d.expiry_date, ''days'', d.expiry_date - t) x
                from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.expiry_date <= t + 60 and', '''type'', d.label, ''expiry'', d.due, ''days'', d.due - t) x
                from public.papers_due(p_company, 60) d join public.employees e on e.id = d.employee_id where d.kind = ''doc'' and');
select public.c79_patch('owner_report_d', 'order by d.expiry_date limit 12', 'order by d.due limit 12');
do $$ declare v record; begin
  for v in select * from (values ('in (''iqama'',''work_permit'')'), ('= ''passport'''), ('in (''national_id'',''health'',''driving'')')) z(t) loop
    perform public.c79_patch('owner_report_x', '(select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.doc_type ' || v.t || ' and d.expiry_date <= t + 60)',
      '(select count(*) from public.papers_due(p_company, 60) z where z.kind = ''doc'' and z.label ' || v.t || ')');
  end loop; end $$;
select public.c79_patch('owner_report_x', '(select count(*) from public.contracts c join public.employees e on e.id = c.employee_id where c.company_id = p_company and c.status = ''active'' and e.end_date is null and c.end_date between t and t + 60)', '(select count(*) from public.papers_due(p_company, 60) z where z.kind = ''contract'')');
select public.c79_patch('expat_digest', '(select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and not e.is_saudi and e.end_date is null
                   and d.doc_type in (''iqama'',''work_permit'') and d.expiry_date between public.riyadh_today() - 365 and public.riyadh_today() + 30)', '(select count(*) from public.papers_due(p_company, 30) d join public.employees e on e.id = d.employee_id where not e.is_saudi and d.label in (''iqama'',''work_permit''))');
select public.c79_patch('expat_overview', 'and d.expiry_date is not null and d.expiry_date <= t + 90)', 'and d.id in (select z.id from public.papers_due(p_company, 90) z where z.kind = ''doc''))');
select public.c79_patch('own_dept_figs', '(select count(*) from public.employee_documents c where c.employee_id = any(x.ids) and c.expiry_date < t)', '(select count(*) from public.papers_due(p_company, -1) c where c.employee_id = any(x.ids) and c.kind = ''doc'')');
select public.c79_patch('kri_metric', '(select count(*) from public.employee_documents where company_id = p_company and expiry_date < td)', '(select count(*) from public.papers_due(p_company, -1) z where z.kind = ''doc'')');

-- ---------- S3: how late a debt is, counted to the end of the period or to today, whichever comes first ----------
select public.c79_patch('company_analytics', 'p_to - s.due_date age', 'least(p_to, public.riyadh_today()) - s.due_date age');
select public.c79_patch('company_analytics', 'p_to - b.due_date age', 'least(p_to, public.riyadh_today()) - b.due_date age');

-- ---------- I13: a letter by its number or subject, for whoever may read it ----------
select public.c79_patch('quick_find_more', '''project'', coalesce(', '''corr'', coalesce((select jsonb_agg(to_jsonb(x)) from (select c.id, c.no, case when c.conf = ''normal'' then c.subject else c.no end t from public.corr_items c where c.company_id = p_company and position(q.v in public.cs_norm(concat_ws('' '', c.no, c.their_no, c.subject, c.party))) > 0 order by c.date desc limit 4) x), ''[]''),
    ''project'', coalesce(');

drop function public.c79_patch(text, text, text, int);
drop function public.c79_at_work(text, int);
notify pgrst, 'reload schema';
