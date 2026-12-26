-- 0379: what round 3 of the trial company found in stores, gate, safety, camps, letters and the figures (findings I)
--   the storekeeper sees what each warehouse holds and, like the guard, the name of whoever asks; a request for supplies rings the one who issues
--   failed safety rounds and work injuries are told in the bell and named in the period report
--   a sale of goods out of a branch's warehouse belongs to that branch when its seller has none; older ones are pointed at on the branches page
--   one rule for who has left, for the age of a debt in a period that has not ended yet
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
-- what waits after the rounds: violations still open, those past their date, and lists whose round is due (the page counts the same)
create or replace function public.safety_rounds(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('n', count(*), 'late', count(*) filter (where s.action_due < public.riyadh_today()),
      'due', (select count(*) from jsonb_array_elements(public.safety_insp_due(p_company)) d where (d->>'late')::boolean))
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
-- At work on a day: started by then and not gone; the last day is still a working day. A period that has not ended is counted as of today, and nobody
-- has left before his last day is over.
select public.c79_patch('branch_summary', 'e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)', 'e.hire_date <= least(p_to, public.riyadh_today()) and (e.end_date is null or e.end_date >= least(p_to, public.riyadh_today()))');
select public.c79_patch('group_summary_local', 'e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)', 'e.hire_date <= least(p_to, public.riyadh_today()) and (e.end_date is null or e.end_date >= least(p_to, public.riyadh_today()))');
select public.c79_patch('company_analytics', 'end_date between p_from and p_to', 'end_date between p_from and least(p_to, public.riyadh_today() - 1)', 4);
select public.c79_patch('owner_report_d', 'e.end_date >= p_a and e.end_date < p_b', 'e.end_date >= p_a and e.end_date < least(p_b, public.riyadh_today())');
select public.c79_patch('period_stats', 'e.end_date >= w.a and e.end_date < w.b', 'e.end_date >= w.a and e.end_date < least(w.b, public.riyadh_today())');

-- ---------- S3: how late a debt is, counted to the end of the period or to today, whichever comes first ----------
select public.c79_patch('company_analytics', 'p_to - s.due_date age', 'least(p_to, public.riyadh_today()) - s.due_date age');
select public.c79_patch('company_analytics', 'p_to - b.due_date age', 'least(p_to, public.riyadh_today()) - b.due_date age');

-- ---------- I13: a letter by its number or subject, for whoever may read it ----------
select public.c79_patch('quick_find_more', '''project'', coalesce(', '''corr'', coalesce((select jsonb_agg(to_jsonb(x)) from (select c.id, c.no, case when c.conf = ''normal'' then c.subject else c.no end t from public.corr_items c where c.company_id = p_company and position(q.v in public.cs_norm(concat_ws('' '', c.no, c.their_no, c.subject, c.party))) > 0 order by c.date desc limit 4) x), ''[]''),
    ''project'', coalesce(');

drop function public.c79_patch(text, text, text, int);
notify pgrst, 'reload schema';
