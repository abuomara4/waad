-- 0272: the branch on every journal line (owner's decision 2026-12-16 «سجل الفرع في القيود»).
-- Until now journal_entries / journal_lines carried no branch, so a member limited to some branches (0138) saw the whole company in every
-- figure built from the books (profit and loss, trial balance, balance sheet, cash, receivables, payables, dashboards, forecasts, budgets).
-- Now:
--  * journal_lines.branch_id (null = company level / head office) is filled at posting time by post_journal: the line's own branch when the
--    caller names one ('br' key, even null), else the branch of the source document (je_source_branch, one rule per journal source), else the
--    branch of the line's cost centre. Entries that span branches (payroll, salary payments, depreciation, year close, withholding remittance,
--    FX revaluation, expected credit losses, leave provision, allocations, opening balances) pass one line per branch; their totals per
--    account are unchanged. Reversals copy the branch of the line they reverse.
--  * journal_entries.branch_ids = the distinct branches of its lines (an entry is shown to a limited member when one of its lines is his).
--  * Reports read the lines through jl_rows(company[, branch]) (an inlined set, the caller's scope computed once per query, 0219): a limited
--    member sees only the lines of his branches; company-level lines are hidden from him. Unlimited roles see everything, and the profit and
--    loss, trial balance and balance sheet take an optional branch (the nil uuid = company-level lines only).
--  * Company-wide runs and the bank (reconciliation, statement matching, zakat, FX revaluation, contract revenue, expected credit losses,
--    depreciation, allocations, withholding remittance) need a member who sees every branch (need_all_branches).
--  * Manual entries: a limited member must give every line one of his branches.
--  * Existing lines are back-filled from their source documents; payroll, depreciation, year-close, opening, withholding and FX entries are
--    split by branch when their per-account totals come out identical; reversals follow their originals. Lines that cannot be attributed stay null.

alter table public.journal_lines add column if not exists branch_id uuid references public.branches(id);
alter table public.journal_entries add column if not exists branch_ids uuid[] not null default '{}';
create index if not exists journal_lines_co_branch on public.journal_lines(company_id, branch_id, account_code);
-- a stock posting finds its warehouse (and so its branch) through the move's source document
create index if not exists stock_moves_source on public.stock_moves(source_id) where source_id is not null;

-- ---------- scope helpers ----------
-- the branches a report may show: null = every line; otherwise the lines whose branch is in the list (the nil uuid stands for company-level
-- lines). No signed-in user (jobs, nightly runs) = the whole company; a named branch must be one of the caller's; the GUC waad.rb (the
-- management report's branch filter, 0170) applies when no branch is passed.
create or replace function public.jl_scope(p_company uuid, p_branch uuid default null) returns uuid[]
language plpgsql stable parallel restricted security definer set search_path = public as $$
declare sc uuid[]; b uuid := coalesce(p_branch, nullif(current_setting('waad.rb', true), '')::uuid);
begin
  sc := case when (select auth.uid()) is null then null else public.branch_scope(p_company) end;
  if b is null then return sc; end if;
  if sc is null or b = any(sc) then return array[b]; end if;
  raise exception 'الفرع خارج الفروع المسموحة لك' using errcode = '42501';
end $$;
revoke all on function public.jl_scope(uuid, uuid) from public, anon, authenticated;

-- the branches whose lines the caller may NOT see in a report: empty when he sees everything (the common case), else every other branch of
-- the company and the nil uuid (company-level lines). Excluding a set keeps the planner's row estimates right ("<> all" of an unknown list is
-- estimated as most rows), so a report keeps the plan, parallel workers included, it had before 0272 (load test: 300,000 lines, the trial
-- balance 83 ms as before; an "is null or = any" filter was estimated at 5 % and took 430 ms).
create or replace function public.jl_excl(p_company uuid, p_branch uuid default null) returns uuid[]
language plpgsql stable parallel restricted security definer set search_path = public as $$
declare sc uuid[] := public.jl_scope(p_company, p_branch);
begin
  if sc is null then return '{}'::uuid[]; end if;
  return array(select z.x from (select b.id x from public.branches b where b.company_id = p_company
                                union all select '00000000-0000-0000-0000-000000000000'::uuid) z where not (z.x = any(sc)));
end $$;
revoke all on function public.jl_excl(uuid, uuid) from public, anon, authenticated;

-- the company's journal lines the caller may see. A plain SQL set function (no definer, no SET) is inlined by the planner, so the filters
-- of each report still reach the indexes; the scope is one init-plan, never a call per row.
create or replace function public.jl_rows(p_company uuid, p_branch uuid default null) returns setof public.journal_lines
language sql stable parallel restricted as $$
  select l.* from public.journal_lines l
   where l.company_id = p_company
     and coalesce(l.branch_id, '00000000-0000-0000-0000-000000000000'::uuid) <> all(((select public.jl_excl(p_company, p_branch)))::uuid[])
$$;
revoke all on function public.jl_rows(uuid, uuid) from public, anon, authenticated;

-- the branches of every company where the caller is limited (RLS sets, 0219)
create or replace function public.scoped_branch_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select unnest(public.branch_scope(m.company_id)) from public.members m where m.user_id = (select auth.uid())
$$;
revoke all on function public.scoped_branch_ids() from public, anon;
grant execute on function public.scoped_branch_ids() to authenticated;

-- for the screens: is the caller limited to some branches, and which (null for an outsider)
create or replace function public.my_branch_scope(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when public.is_member(p_company) then
    jsonb_build_object('limited', public.branch_scope(p_company) is not null, 'branches', to_jsonb(coalesce(public.branch_scope(p_company), '{}'::uuid[]))) end
$$;
revoke all on function public.my_branch_scope(uuid) from public, anon;
grant execute on function public.my_branch_scope(uuid) to authenticated;

-- company-wide runs and the bank: a member limited to some branches would act on (and read) the other branches' books
create or replace function public.need_all_branches(p_company uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if (select auth.uid()) is not null and coalesce(cardinality(public.branch_scope(p_company)), 0) > 0 then
    raise exception 'هذه العملية على مستوى المنشأة كلها وتحتاج مستخدما يرى كل الفروع' using errcode = '42501';
  end if;
end $$;
revoke all on function public.need_all_branches(uuid) from public, anon, authenticated;

-- an asset's branch: its cost centre's, else its custodian's
create or replace function public.asset_branch(p_asset uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select c.branch_id from public.cost_centers c where c.id = f.cost_center_id), (select e.branch_id from public.employees e where e.id = f.custodian_id))
    from public.fixed_assets f where f.id = p_asset
$$;
revoke all on function public.asset_branch(uuid) from public, anon, authenticated;

-- the branch of a journal entry's source document (one rule per source of journal_entries_source_check); null = company level
create or replace function public.je_source_branch(p_company uuid, p_source text, p_source_id uuid) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare b uuid;
begin
  if p_source_id is null then return null; end if;
  if p_source = 'sales' then
    select s.branch_id into b from public.sales_invoices s where s.id = p_source_id and s.company_id = p_company;
  elsif p_source = 'purchase' then                                     -- a bill, or a goods receipt posted before its bill
    select x.branch_id into b from public.purchase_bills x where x.id = p_source_id and x.company_id = p_company;
    if not found then
      select coalesce(o.branch_id, w.branch_id) into b from public.goods_receipts g left join public.purchase_orders o on o.id = g.order_id
        left join public.warehouses w on w.id = g.warehouse_id where g.id = p_source_id and g.company_id = p_company;
    end if;
  elsif p_source in ('receipt','payment','loyalty','wht','ecl','giftcard') then   -- receipts, payments, points, withholding, bad debts, card use
    select y.branch_id into b from public.payments y where y.id = p_source_id and y.company_id = p_company;
    if not found and p_source = 'giftcard' then                        -- a card sold: the seller's branch
      select m.branch_id into b from public.gift_cards g join public.members m on m.company_id = g.company_id and m.user_id = g.created_by
       where g.id = p_source_id and g.company_id = p_company;
    end if;
  elsif p_source in ('sales_return','purchase_return') then           -- a credit or debit note: its invoice's or bill's branch
    select coalesce(s.branch_id, x.branch_id) into b from public.credit_notes c left join public.sales_invoices s on s.id = c.doc_id
      left join public.purchase_bills x on x.id = c.doc_id where c.id = p_source_id and c.company_id = p_company;
  elsif p_source = 'stock' then                                        -- adjustments, issues to projects, counts: the warehouse's branch
    select w.branch_id into b from public.stock_moves m join public.warehouses w on w.id = m.warehouse_id
     where m.source_id = p_source_id and m.company_id = p_company order by m.created_at limit 1;
    if b is null then select w.branch_id into b from public.stock_counts c join public.warehouses w on w.id = c.warehouse_id where c.id = p_source_id; end if;
  elsif p_source = 'payroll' then                                      -- runs and weeks pass a branch per line; a waived carry is one employee's
    select e.branch_id into b from public.payroll_carry_waivers v join public.employees e on e.id = v.employee_id where v.id = p_source_id;
  elsif p_source in ('advance','expense','trip') then                  -- an employee's request, leave paid in advance or travel ticket
    select e.branch_id into b from public.requests r join public.employees e on e.id = r.employee_id where r.id = p_source_id and r.company_id = p_company;
    if not found then select e.branch_id into b from public.leave_advances a join public.employees e on e.id = a.employee_id where a.id = p_source_id; end if;
    if not found then select e.branch_id into b from public.travel_tickets t join public.employees e on e.id = t.employee_id where t.id = p_source_id; end if;
  elsif p_source = 'asset' then
    b := public.asset_branch(p_source_id);
  elsif p_source = 'cheque' then
    select coalesce(y.branch_id, s.branch_id, x.branch_id) into b from public.cheques q left join public.payments y on y.id = q.payment_id
      left join public.sales_invoices s on s.id = q.invoice_id left join public.purchase_bills x on x.id = q.bill_id where q.id = p_source_id and q.company_id = p_company;
  elsif p_source = 'petty' then                                        -- a fund or a claim on it: the custodian's branch
    select e.branch_id into b from public.petty_funds f join public.employees e on e.id = f.employee_id where f.id = p_source_id;
    if not found then
      select e.branch_id into b from public.petty_claims c join public.petty_funds f on f.id = c.fund_id join public.employees e on e.id = f.employee_id where c.id = p_source_id;
    end if;
  elsif p_source = 'vehicle' then
    select coalesce(d1.branch_id, d2.branch_id) into b from public.vehicle_logs g join public.vehicles v on v.id = g.vehicle_id
      left join public.employees d1 on d1.id = g.driver_id left join public.employees d2 on d2.id = v.driver_id where g.id = p_source_id;
  elsif p_source = 'prepaid' then
    select c.branch_id into b from public.prepaid_schedules s join public.cost_centers c on c.id = s.cost_center_id where s.id = p_source_id;
  elsif p_source in ('loan','guarantee') then                          -- a facility tied to a project follows the project
    select c.branch_id into b from public.bank_facilities f join public.projects p on p.id = f.project_id join public.cost_centers c on c.id = p.cost_center_id where f.id = p_source_id;
  elsif p_source = 'project' then
    select c.branch_id into b from public.projects p join public.cost_centers c on c.id = p.cost_center_id where p.id = p_source_id;
    if not found then
      select c.branch_id into b from public.project_equipment_logs g join public.projects p on p.id = g.project_id join public.cost_centers c on c.id = p.cost_center_id where g.id = p_source_id;
    end if;
  elsif p_source = 'pos' then                                          -- a till shift: the branch of its sales, else the cashier's
    select s.branch_id into b from public.sales_invoices s where s.pos_shift_id = p_source_id and s.branch_id is not null order by s.created_at desc limit 1;
    if b is null then select m.branch_id into b from public.pos_shifts h join public.members m on m.company_id = h.company_id and m.user_id = h.opened_by where h.id = p_source_id; end if;
  elsif p_source = 'production' then
    select w.branch_id into b from public.production_orders o join public.warehouses w on w.id = o.warehouse_id where o.id = p_source_id;
  elsif p_source = 'landed' then
    select x.branch_id into b from public.landed_costs l join public.purchase_bills x on x.id = l.bill_ids[1] where l.id = p_source_id;
  elsif p_source = 'deferred' then
    select coalesce(s.branch_id, c.branch_id) into b from public.deferred_schedules d left join public.sales_invoices s on s.id = d.invoice_id
      left join public.cost_centers c on c.id = d.cost_center_id where d.id = p_source_id;
  elsif p_source = 'lease' then
    select c.branch_id into b from public.leases l join public.cost_centers c on c.id = l.cost_center_id where l.id = p_source_id;
  elsif p_source = 'legal' then
    select e.branch_id into b from public.legal_cases c join public.employees e on e.id = c.employee_id where c.id = p_source_id;
  end if;
  return b;
end $$;
revoke all on function public.je_source_branch(uuid, text, uuid) from public, anon, authenticated;

-- ---------- posting ----------
create or replace function public.post_journal(p_company uuid, p_date date, p_memo text, p_source text, p_source_id uuid, p_lines jsonb, p_reverses uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare jid uuid; l jsonb; d numeric := 0; c numeric := 0; n int := 0; pre text; dcc uuid := nullif(current_setting('waad.cc', true), '')::uuid; r record; dr uuid[];
  dbr uuid; sc uuid[]; rl jsonb; brs uuid[];
begin
  for l in select * from jsonb_array_elements(p_lines) loop
    if round(coalesce((l->>'d')::numeric,0),2) = 0 and round(coalesce((l->>'c')::numeric,0),2) = 0 then continue; end if;
    if not exists(select 1 from public.accounts where company_id = p_company and code = l->>'a' and not is_header) then
      raise exception 'الحساب % غير موجود أو رئيسي', l->>'a'; end if;
    if nullif(l->>'cc', '') is not null and not exists(select 1 from public.cost_centers where id = (l->>'cc')::uuid and company_id = p_company) then
      raise exception 'مركز التكلفة غير موجود'; end if;
    if nullif(l->>'br', '') is not null and not exists(select 1 from public.branches where id = (l->>'br')::uuid and company_id = p_company) then
      raise exception 'الفرع لا يخص هذه المنشأة'; end if;
    d := d + round(coalesce((l->>'d')::numeric,0),2); c := c + round(coalesce((l->>'c')::numeric,0),2); n := n + 1;
  end loop;
  if n < 2 or d <> c then raise exception 'قيد غير متوازن (مدين % / دائن %)', d, c; end if;
  if dcc is not null and not exists(select 1 from public.cost_centers where id = dcc and company_id = p_company) then dcc := null; end if;
  -- a manual entry by a member limited to some branches: every line names one of his branches (0272)
  if p_source = 'manual' and (select auth.uid()) is not null then
    sc := public.branch_scope(p_company);                              -- '{}' = not a member: the calling function decides
    if coalesce(cardinality(sc), 0) > 0 and exists(select 1 from jsonb_array_elements(p_lines) x
                                  where (round(coalesce((x->>'d')::numeric,0),2) <> 0 or round(coalesce((x->>'c')::numeric,0),2) <> 0)
                                    and not coalesce(nullif(x->>'br', '')::uuid = any(sc), false)) then
      raise exception 'اختر لكل سطر فرعا من فروعك' using errcode = '42501'; end if;
  end if;
  -- each kept line with its cost centre and branch: the branch the caller gave ('br', null = company level), else the source document's,
  -- else the cost centre's (0272)
  dbr := public.je_source_branch(p_company, p_source, p_source_id);
  select coalesce(jsonb_agg(z.x order by z.o), '[]'::jsonb) into rl from (
    select t.o, t.x || jsonb_build_object('cc', k.cc, 'br', case when t.x ? 'br' then nullif(t.x->>'br', '')::uuid else coalesce(dbr, cb.branch_id) end) x
      from jsonb_array_elements(p_lines) with ordinality t(x, o)
      join public.accounts a on a.company_id = p_company and a.code = t.x->>'a'
      cross join lateral (select coalesce(nullif(t.x->>'cc', '')::uuid, case when a.type in ('rev','exp') then dcc end) cc) k
      left join public.cost_centers cb on cb.id = k.cc
     where round(coalesce((t.x->>'d')::numeric,0),2) <> 0 or round(coalesce((t.x->>'c')::numeric,0),2) <> 0) z;
  brs := array(select distinct (x->>'br')::uuid from jsonb_array_elements(rl) x where x->>'br' is not null order by 1);
  pre := case p_source when 'manual' then 'JV' when 'reversal' then 'RJ' when 'opening' then 'OB' else 'AJ' end;
  insert into public.journal_entries(company_id, no, date, memo, source, source_id, reverses, branch_ids)
  values (p_company, public.next_doc_no(p_company, pre), p_date, p_memo, p_source, p_source_id, p_reverses, coalesce(brs, '{}')) returning id into jid;
  insert into public.journal_lines(entry_id, company_id, account_code, debit, credit, cost_center_id, memo, branch_id)
  select jid, p_company, x->>'a', round(coalesce((x->>'d')::numeric,0),2), round(coalesce((x->>'c')::numeric,0),2), (x->>'cc')::uuid,
         left(nullif(trim(x->>'m'), ''), 200), (x->>'br')::uuid
    from jsonb_array_elements(rl) with ordinality t(x, o) order by t.o;
  -- the k-th kept line ↔ the k-th inserted line (ids follow the insert order); counted over every kept line, then the ones with dimensions
  for r in with src as (select x, o rn from jsonb_array_elements(rl) with ordinality t(x, o)),
                ins as (select id, row_number() over (order by id) rn from public.journal_lines where entry_id = jid)
           select ins.id, src.x->'dims' dims from src join ins on ins.rn = src.rn where src.x ? 'dims' loop
    dr := public.jl_dims_row(p_company, r.dims);
    if dr is not null then
      insert into public.journal_line_dims(line_id, company_id, d1, d2, d3, d4, d5, d6, d7, d8, d9, d10) values (r.id, p_company, dr[1], dr[2], dr[3], dr[4], dr[5], dr[6], dr[7], dr[8], dr[9], dr[10]);
    end if;
  end loop;
  return jid;
end $$;

-- a receipt or payment against a document belongs to the document's branch (before: the recording user's default branch), so a branch's
-- receivable and payable lines settle in that branch (0272)
create or replace function public.branch_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare b public.branches; d uuid;
begin
  if tg_table_name = 'payments' and new.branch_id is null and tg_op = 'INSERT' then
    if new.invoice_id is not null then select s.branch_id into new.branch_id from public.sales_invoices s where s.id = new.invoice_id and s.company_id = new.company_id;
    elsif new.bill_id is not null then select x.branch_id into new.branch_id from public.purchase_bills x where x.id = new.bill_id and x.company_id = new.company_id; end if;
  end if;
  if tg_table_name in ('sales_invoices','purchase_bills','payments','sales_orders','purchase_orders') and new.branch_id is null and tg_op = 'INSERT' then
    select m.branch_id into d from public.members m where m.company_id = new.company_id and m.user_id = auth.uid();
    new.branch_id := d;
  end if;
  if new.branch_id is null then return new; end if;
  select * into b from public.branches where id = new.branch_id;
  if not found or b.company_id <> new.company_id then raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  -- documents: the branch's cost centre when none was chosen (a project or another centre stays as chosen)
  if tg_table_name in ('sales_invoices','purchase_bills','purchase_orders') then   -- nested: other tables have no cost_center_id
    if new.cost_center_id is null and b.cost_center_id is not null then new.cost_center_id := b.cost_center_id; end if;
  end if;
  return new;
end $$;

-- ---------- read rules (RLS, sets computed once per query, 0219) ----------
drop policy if exists jl_branch on public.journal_lines;
create policy jl_branch on public.journal_lines as restrictive for select
  using (company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids()));
drop policy if exists je_branch on public.journal_entries;
create policy je_branch on public.journal_entries as restrictive for select
  using (company_id in (select public.unscoped_cos()) or branch_ids && array(select public.scoped_branch_ids()));
drop policy if exists jld_branch on public.journal_line_dims;
create policy jld_branch on public.journal_line_dims as restrictive for select
  using (company_id in (select public.unscoped_cos()) or line_id in (select l.id from public.journal_lines l));
-- a journal draft is shown to a limited member when he wrote it or every line is in his branches
drop policy if exists jd_branch on public.journal_drafts;
create policy jd_branch on public.journal_drafts as restrictive for select
  using (company_id in (select public.unscoped_cos()) or created_by = (select auth.uid())
         or not exists(select 1 from jsonb_array_elements(lines) x where not coalesce(nullif(x->>'br', '')::uuid in (select public.scoped_branch_ids()), false)));

-- ---------- entries that span branches: one line per branch, the same totals per account ----------
-- a payroll run's accrual: expense by cost centre and branch, the balance-sheet side by branch, so each branch's part balances on its own
create or replace function public.payroll_je_lines(p_run uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(y), '[]'::jsonb) from (
    select jsonb_build_object('a','5200','d', sum(l.gross + l.arrears + l.overtime + l.bonus - l.absence - l.att_absence - l.late_deduction - l.sick_deduction - l.damages),
                              'cc', e.cost_center_id, 'br', e.branch_id) y
      from public.payroll_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run group by e.cost_center_id, e.branch_id
    union all
    select jsonb_build_object('a','5210','d', sum(l.employer_gosi), 'cc', e.cost_center_id, 'br', e.branch_id)
      from public.payroll_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run group by e.cost_center_id, e.branch_id
    union all
    select v.y from (select e.branch_id b, coalesce(sum(l.carry_out), 0) co, coalesce(sum(l.gosi), 0) + coalesce(sum(l.employer_gosi), 0) g,
                            coalesce(sum(l.advance + l.leave_paid + l.carry_in), 0) adv, coalesce(sum(l.deductions + l.penalty_fine), 0) fines, coalesce(sum(l.net), 0) n
                       from public.payroll_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run group by e.branch_id) s
    cross join lateral (values (jsonb_build_object('a','1500','d',s.co,'br',s.b)), (jsonb_build_object('a','2400','c',s.g,'br',s.b)), (jsonb_build_object('a','1500','c',s.adv,'br',s.b)),
                               (jsonb_build_object('a','2450','c',s.fines,'br',s.b)), (jsonb_build_object('a','2300','c',s.n,'br',s.b))) v(y)) q
$$;
revoke all on function public.payroll_je_lines(uuid) from public, anon, authenticated;

create or replace function public.payroll_pay_je_lines(p_run uuid, p_account text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(v.y), '[]'::jsonb) from (select e.branch_id b, coalesce(sum(l.net), 0) n from public.payroll_lines l join public.employees e on e.id = l.employee_id
                                                       where l.run_id = p_run group by e.branch_id) s
    cross join lateral (values (jsonb_build_object('a','2300','d',s.n,'br',s.b)), (jsonb_build_object('a',p_account,'c',s.n,'br',s.b))) v(y)
$$;
revoke all on function public.payroll_pay_je_lines(uuid, text) from public, anon, authenticated;

create or replace function public.wage_week_je_lines(p_week uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(y), '[]'::jsonb) from (
    select jsonb_build_object('a','5200','d', sum(l.gross), 'cc', e.cost_center_id, 'br', e.branch_id) y
      from public.wage_week_lines l join public.employees e on e.id = l.employee_id where l.week_id = p_week group by e.cost_center_id, e.branch_id
    union all
    select v.y from (select e.branch_id b, coalesce(sum(l.deductions), 0) dd, coalesce(sum(l.net), 0) n
                       from public.wage_week_lines l join public.employees e on e.id = l.employee_id where l.week_id = p_week group by e.branch_id) s
    cross join lateral (values (jsonb_build_object('a','2450','c',s.dd,'br',s.b)), (jsonb_build_object('a','2300','c',s.n,'br',s.b))) v(y)) q
$$;
revoke all on function public.wage_week_je_lines(uuid) from public, anon, authenticated;

create or replace function public.wage_week_pay_je_lines(p_week uuid, p_account text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(v.y), '[]'::jsonb) from (select e.branch_id b, coalesce(sum(l.net), 0) n from public.wage_week_lines l join public.employees e on e.id = l.employee_id
                                                       where l.week_id = p_week group by e.branch_id) s
    cross join lateral (values (jsonb_build_object('a','2300','d',s.n,'br',s.b)), (jsonb_build_object('a',p_account,'c',s.n,'br',s.b))) v(y)
$$;
revoke all on function public.wage_week_pay_je_lines(uuid, text) from public, anon, authenticated;

create or replace function public.payroll_approve(p_run uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; t record; me date; je uuid; pp record;
begin
  select * into r from public.payroll_runs where id = p_run for update;
  perform public.require_role(r.company_id, array['owner','finance']);
  if r.status <> 'draft' then raise exception 'المسير معتمد مسبقاً'; end if;
  select count(*) c into t from public.payroll_lines where run_id = p_run;
  if t.c = 0 then raise exception 'المسير فارغ'; end if;
  insert into public.accounts(company_id, code, name, type, parent_code, is_header)
  values (r.company_id, '2450', 'غرامات العاملين — لصالح العمال (م73)', 'liab', '2000', false) on conflict do nothing;
  me := (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date;
  -- one line per account, cost centre and branch (0272): the totals per account are those of the run
  je := public.post_journal(r.company_id, me, 'استحقاق رواتب ' || lpad(r.month::text,2,'0') || '/' || r.year, 'payroll', r.id, public.payroll_je_lines(p_run));
  select * into pp from public.payroll_period(r.company_id, r.year, r.month);
  update public.payroll_runs set status = 'approved', approved_by = auth.uid(), approved_at = now(), att_from = pp.ps, att_to = least(pp.pe, me) where id = p_run;
  return je;
end $$;

create or replace function public.payroll_mark_paid(p_run uuid, p_account text default '1120') returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; je uuid;
begin
  select * into r from public.payroll_runs where id = p_run for update;
  perform public.require_role(r.company_id, array['owner','finance']);
  if r.status <> 'approved' then raise exception 'اعتمد المسير قبل الصرف'; end if;
  je := public.post_journal(r.company_id, coalesce(r.pay_date, current_date), 'صرف رواتب ' || lpad(r.month::text,2,'0') || '/' || r.year, 'payroll_pay', r.id,
    public.payroll_pay_je_lines(p_run, p_account));
  update public.payroll_runs set status = 'paid', paid_at = now() where id = p_run;
  return je;
end $$;

create or replace function public.wage_week_approve(p_week uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare w public.wage_weeks; t record; je uuid;
begin
  select * into w from public.wage_weeks where id = p_week for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_role(w.company_id, array['owner','finance']);
  if w.status <> 'draft' then raise exception 'مسير الأسبوع معتمد مسبقا'; end if;
  select count(*) filter (where gross > 0) c into t from public.wage_week_lines where week_id = p_week;
  if t.c = 0 then raise exception 'لا أجور في هذا الأسبوع'; end if;
  insert into public.accounts(company_id, code, name, type, parent_code, is_header)
  values (w.company_id, '2450', 'غرامات العاملين — لصالح العمال (م73)', 'liab', '2000', false) on conflict do nothing;
  je := public.post_journal(w.company_id, w.week_end, 'أجور عمال اليومية ' || to_char(w.week_start, 'YYYY-MM-DD') || ' – ' || to_char(w.week_end, 'YYYY-MM-DD'), 'payroll', w.id,
    public.wage_week_je_lines(p_week));
  update public.wage_weeks set status = 'approved', approved_by = auth.uid(), approved_at = now(), entry_id = je where id = p_week;
  return je;
end $$;

create or replace function public.wage_week_mark_paid(p_week uuid, p_account text default '1120') returns uuid
language plpgsql security definer set search_path = public as $$
declare w public.wage_weeks; je uuid;
begin
  select * into w from public.wage_weeks where id = p_week for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_role(w.company_id, array['owner','finance']);
  if w.status <> 'approved' then raise exception 'اعتمد مسير الأسبوع قبل الصرف'; end if;
  if p_account not in ('1110','1120') then raise exception 'اختر الصندوق أو البنك'; end if;
  je := public.post_journal(w.company_id, public.riyadh_today(), 'صرف أجور عمال اليومية ' || to_char(w.week_start, 'YYYY-MM-DD'), 'payroll_pay', w.id,
    public.wage_week_pay_je_lines(p_week, p_account));
  update public.wage_weeks set status = 'paid', paid_at = now(), pay_entry_id = je where id = p_week;
  return je;
end $$;

-- leave provision: each branch's staff against what that branch's lines hold; a member limited to branches sees and posts his branches only
create or replace function public.leave_provision_preview(p_company uuid, p_as_of date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare rows jsonb; tot numeric; booked numeric; sc uuid[];
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'je')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.jl_scope(p_company);
  select coalesce(jsonb_agg(jsonb_build_object('emp', x.id, 'name', x.full_name, 'days', x.days, 'daily', x.daily, 'amount', round(x.days * x.daily, 2)) order by x.full_name), '[]'), coalesce(sum(round(x.days * x.daily, 2)), 0)
    into rows, tot
    from (select e.id, e.full_name, greatest(coalesce(public.annual_leave_unused(e.id, p_as_of), 0), 0) days, round((e.basic + e.housing + e.transport) / 30, 2) daily   -- 0261
            from public.employees e where e.company_id = p_company and e.hire_date <= p_as_of and (e.end_date is null or e.end_date >= p_as_of)
             and (sc is null or coalesce(e.branch_id = any(sc), false))) x;
  select coalesce(sum(l.debit - l.credit), 0) into booked from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
   where l.account_code = '2510' and j.date <= p_as_of;
  return jsonb_build_object('rows', rows, 'total', tot, 'booked', -booked, 'adjust', tot + booked);
end $$;

create or replace function public.leave_provision_post(p_company uuid, p_as_of date) returns uuid
language plpgsql security definer set search_path = public as $$
declare sc uuid[]; ls jsonb;
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'je')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.ensure_hr5_accounts(p_company);
  sc := public.jl_scope(p_company);
  select coalesce(jsonb_agg(v.y), '[]'::jsonb) into ls from (
    select q.b, sum(q.req) + sum(q.bal) adj from (
      select e.branch_id b, round(greatest(coalesce(public.annual_leave_unused(e.id, p_as_of), 0), 0) * round((e.basic + e.housing + e.transport) / 30, 2), 2) req, 0::numeric bal
        from public.employees e where e.company_id = p_company and e.hire_date <= p_as_of and (e.end_date is null or e.end_date >= p_as_of)
      union all
      select l.branch_id, 0, l.debit - l.credit from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where l.account_code = '2510' and j.date <= p_as_of) q
     where sc is null or coalesce(q.b = any(sc), false)
     group by q.b) s
    cross join lateral (values (case when s.adj > 0 then jsonb_build_object('a','5215','d',s.adj,'br',s.b) else jsonb_build_object('a','2510','d',-s.adj,'br',s.b) end),
                               (case when s.adj > 0 then jsonb_build_object('a','2510','c',s.adj,'br',s.b) else jsonb_build_object('a','5215','c',-s.adj,'br',s.b) end)) v(y)
   where abs(s.adj) >= 0.01;
  if jsonb_array_length(ls) = 0 then raise exception 'المخصص مطابق ولا يحتاج قيدا' using errcode = '22023'; end if;
  return public.post_journal(p_company, p_as_of, 'مخصص الإجازات السنوية حتى ' || p_as_of, 'leave_prov', null, ls);
end $$;

create or replace function public.depreciation_run(p_company uuid, p_month date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', p_month)::date; me date; last date; a record; amt numeric; acc numeric; tot numeric := 0; n int := 0;
  dep jsonb := '[]'; jl jsonb := '[]'; k record; eid uuid;
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);
  me := (m + interval '1 month' - interval '1 day')::date;
  if m > date_trunc('month', current_date)::date then raise exception 'لا يُشغّل الإهلاك لشهر مستقبلي'; end if;
  select max(period) into last from public.asset_depreciation where company_id = p_company;
  if last is not null and m <> (last + interval '1 month')::date then raise exception 'شغّل الإهلاك بالترتيب — الشهر التالي %', to_char(last + interval '1 month', 'YYYY-MM'); end if;
  for a in select * from public.fixed_assets where company_id = p_company and status = 'active' and acquire_date <= me loop
    select coalesce(sum(amount), 0) into acc from public.asset_depreciation where asset_id = a.id;
    amt := least(round((a.cost - a.salvage) / a.life_months, 2), a.cost - a.salvage - acc);
    if amt > 0 then dep := dep || jsonb_build_object('id', a.id, 'amt', amt, 'exp', a.expense_account, 'acc', a.accum_account, 'br', public.asset_branch(a.id)); tot := tot + amt; n := n + 1; end if;
  end loop;
  if n = 0 then raise exception 'لا يوجد ما يُهلك في هذا الشهر'; end if;
  -- one pair of lines per account pair and branch of the assets (0272)
  for k in select x->>'exp' e, x->>'acc' c, x->>'br' b, sum((x->>'amt')::numeric) s from jsonb_array_elements(dep) x group by 1, 2, 3 loop
    jl := jl || jsonb_build_array(jsonb_build_object('a', k.e, 'd', k.s, 'br', k.b), jsonb_build_object('a', k.c, 'c', k.s, 'br', k.b));
  end loop;
  eid := public.post_journal(p_company, me, 'إهلاك الأصول الثابتة — ' || to_char(m, 'YYYY-MM'), 'depreciation', null, jl);
  insert into public.asset_depreciation(asset_id, company_id, period, amount, entry_id)
  select (x->>'id')::uuid, p_company, m, (x->>'amt')::numeric, eid from jsonb_array_elements(dep) x;
  return jsonb_build_object('assets', n, 'total', tot, 'month', to_char(m, 'YYYY-MM'));
end $$;

-- year close: revenue and expense closed per branch into each branch's retained earnings (a branch's balance sheet stays whole)
create or replace function public.year_close(p_company uuid, p_year_end date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare last date; ys date; jl jsonb; net numeric; eid uuid; lk date;
begin
  perform public.require_role(p_company, array['owner','admin','finance']);
  if p_year_end is null or p_year_end >= current_date then raise exception 'نهاية السنة المالية يجب أن تكون قبل اليوم'; end if;
  select max(year_end) into last from public.fiscal_closings where company_id = p_company and status = 'closed';
  if last is not null and p_year_end <= last then raise exception 'السنة المنتهية في % مقفلة مسبقاً', last; end if;
  ys := coalesce(last + 1, (select min(date) from public.journal_entries where company_id = p_company), p_year_end);
  if last is not null and p_year_end > (last + interval '1 year')::date then raise exception 'أقفل السنوات بالترتيب — السنة التالية تنتهي في %', (last + interval '1 year')::date; end if;
  jl := public.closing_je_lines(p_company, ys, p_year_end);
  if jl is null then raise exception 'لا توجد إيرادات أو مصروفات في هذه السنة'; end if;
  select coalesce(sum(coalesce((x->>'d')::numeric, 0) - coalesce((x->>'c')::numeric, 0)), 0) into net from jsonb_array_elements(jl) x where x->>'a' <> '3200';
  perform set_config('waad.closing', '1', true);
  eid := public.post_journal(p_company, p_year_end, 'إقفال السنة المالية ' || ys || ' — ' || p_year_end, 'closing', null, jl);
  perform set_config('waad.closing', '', true);
  insert into public.fiscal_closings(company_id, year_start, year_end, entry_id, net_profit) values (p_company, ys, p_year_end, eid, net);
  select books_closed_through into lk from public.companies where id = p_company;
  if lk is null or lk < p_year_end then
    update public.companies set books_closed_through = p_year_end where id = p_company;
    insert into public.period_locks(company_id, action, through, previous, reason) values (p_company, 'close', p_year_end, lk, 'إقفال السنة المالية');
  end if;
  return jsonb_build_object('year_start', ys, 'year_end', p_year_end, 'net_profit', net);
end $$;

create or replace function public.closing_je_lines(p_company uuid, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = public as $$
  with x as (select l.account_code code, l.branch_id br, sum(l.credit - l.debit) bal from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
               join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
              where l.company_id = p_company and a.type in ('rev','exp') and e.date between p_from and p_to and e.source <> 'closing'
              group by l.account_code, l.branch_id having sum(l.credit - l.debit) <> 0)
  select (select jsonb_agg(jsonb_build_object('a', x.code, 'd', greatest(x.bal, 0), 'c', greatest(-x.bal, 0), 'br', x.br) order by x.code, x.br) from x)
      || coalesce((select jsonb_agg(case when s.v >= 0 then jsonb_build_object('a', '3200', 'c', s.v, 'br', s.br) else jsonb_build_object('a', '3200', 'd', -s.v, 'br', s.br) end order by s.br)
                     from (select x.br, sum(x.bal) v from x group by x.br) s where s.v <> 0), '[]'::jsonb)
$$;
revoke all on function public.closing_je_lines(uuid, date, date) from public, anon, authenticated;

-- withholding remitted: each branch's withheld tax leaves that branch's cash
create or replace function public.wht_remit(p_company uuid, p_month date, p_account text, p_date date) returns numeric
language plpgsql security definer set search_path = public as $$
declare ms date := date_trunc('month', p_month)::date; amt numeric; ids uuid[]; jid uuid; d date := coalesce(p_date, current_date);
begin
  perform public.require_fin(p_company, 'purch');
  perform public.need_all_branches(p_company);
  if p_account not in (select code from public.accounts where company_id = p_company and parent_code = '1100' and not is_header) then raise exception 'اختر الصندوق أو البنك'; end if;
  -- the month's open rows are locked and added up in one statement: a second remittance waits, then finds nothing left to pay
  select array_agg(x.id), coalesce(sum(x.tax), 0) into ids, amt
    from (select w.id, w.tax from public.wht_records w where w.company_id = p_company and date_trunc('month', w.date) = ms and w.remitted_at is null for update) x;
  if amt <= 0 then raise exception 'لا توجد ضريبة استقطاع غير مسددة لهذا الشهر'; end if;
  if amt > public.account_balance(p_company, p_account, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, p_account, d); end if;
  jid := public.post_journal(p_company, d, 'سداد ضريبة الاستقطاع لشهر ' || to_char(ms, 'YYYY-MM'), 'wht', null, public.wht_remit_je_lines(ids, p_account));
  update public.wht_records set remitted_at = d, remit_entry = jid where id = any(ids);
  return amt;
end $$;

create or replace function public.wht_remit_je_lines(p_ids uuid[], p_account text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(v.y), '[]'::jsonb) from (select p.branch_id b, sum(w.tax) t from public.wht_records w left join public.payments p on p.id = w.tax_payment_id
                                                       where w.id = any(p_ids) group by p.branch_id) s
    cross join lateral (values (jsonb_build_object('a','2360','d',s.t,'br',s.b)), (jsonb_build_object('a',p_account,'c',s.t,'br',s.b))) v(y)
$$;
revoke all on function public.wht_remit_je_lines(uuid[], text) from public, anon, authenticated;

-- FX revaluation: the open invoices and bills of each branch move that branch's receivable / payable and gain / loss
create or replace function public.fx_je_lines(p_det jsonb) returns jsonb
language sql stable security definer set search_path = public as $$
  with x as (select d->>'kind' k, (d->>'diff')::numeric df, coalesce(s.branch_id, b.branch_id) br from jsonb_array_elements(p_det) d
               left join public.sales_invoices s on s.id = (d->>'id')::uuid left join public.purchase_bills b on b.id = (d->>'id')::uuid),
  g as (select x.br, coalesce(sum(df) filter (where k = 'sales'), 0) ar, -coalesce(sum(df) filter (where k <> 'sales'), 0) ap,
               coalesce(sum(df) filter (where df > 0), 0) gn, -coalesce(sum(df) filter (where df < 0), 0) ls from x group by x.br)
  select coalesce(jsonb_agg(v.y order by v.o, g.br), '[]'::jsonb) from g cross join lateral (values
      (1, case when g.ar > 0 then jsonb_build_object('a', '1200', 'd', g.ar, 'br', g.br) when g.ar < 0 then jsonb_build_object('a', '1200', 'c', -g.ar, 'br', g.br) end),
      (2, case when g.ap > 0 then jsonb_build_object('a', '2100', 'c', g.ap, 'br', g.br) when g.ap < 0 then jsonb_build_object('a', '2100', 'd', -g.ap, 'br', g.br) end),
      (3, case when g.gn > 0 then jsonb_build_object('a', '4950', 'c', g.gn, 'br', g.br) end),
      (4, case when g.ls > 0 then jsonb_build_object('a', '5950', 'd', g.ls, 'br', g.br) end)) v(o, y)
   where v.y is not null
$$;
revoke all on function public.fx_je_lines(jsonb) from public, anon, authenticated;

create or replace function public.fx_revalue(p_company uuid, p_date date, p_rates jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare det jsonb; d jsonb; lines jsonb; g numeric := 0; l numeric := 0; jid uuid; rid uuid; vid uuid; rev jsonb := '[]';
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  perform public.ensure_fin2_accounts(p_company);
  if p_date is null or p_date > current_date then raise exception 'تاريخ إعادة التقييم لا يكون في المستقبل'; end if;
  if exists(select 1 from public.fx_revaluations where company_id = p_company and date = p_date) then raise exception 'أُعيد التقييم في هذا التاريخ'; end if;
  det := public.fx_reval_preview(p_company, p_date, p_rates);
  if jsonb_array_length(det) = 0 then raise exception 'لا توجد فروق صرف على المستندات المفتوحة'; end if;
  for d in select * from jsonb_array_elements(det) loop
    if (d->>'diff')::numeric > 0 then g := g + (d->>'diff')::numeric; else l := l - (d->>'diff')::numeric; end if;
  end loop;
  lines := public.fx_je_lines(det);
  vid := gen_random_uuid();
  jid := public.post_journal(p_company, p_date, 'إعادة تقييم العملات الأجنبية ' || p_date, 'fx', vid, lines);
  select coalesce(jsonb_agg(case when x ? 'd' then jsonb_build_object('a', x->>'a', 'c', x->'d', 'br', x->'br') else jsonb_build_object('a', x->>'a', 'd', x->'c', 'br', x->'br') end), '[]') into rev from jsonb_array_elements(lines) x;
  rid := public.post_journal(p_company, p_date + 1, 'عكس إعادة تقييم العملات ' || p_date, 'fx', vid, rev, jid);
  insert into public.fx_revaluations(id, company_id, date, rates, gain, loss, details, entry_id, reversal_id)
  values (vid, p_company, p_date, coalesce(p_rates, '{}'), g, l, det, jid, rid);
  return vid;
end $$;

-- expected credit losses by branch: each branch's receivables against the allowance its lines hold
create or replace function public.ecl_by_branch(p_company uuid, p_date date, p_rt jsonb)
returns table(br uuid, nd numeric, a1 numeric, a2 numeric, a3 numeric, a4 numeric, req numeric, bef numeric)
language sql stable security definer set search_path = public as $$
  with d as (select coalesce(i.branch_id, '00000000-0000-0000-0000-000000000000'::uuid) b, p_date - i.due_date age, i.total - public.paid_on(i.id) rem from public.sales_invoices i
              where i.company_id = p_company and i.status = 'posted' and i.date <= p_date),
  k as (select b, coalesce(sum(rem) filter (where rem > 0 and age <= 0), 0) nd, coalesce(sum(rem) filter (where rem > 0 and age between 1 and 30), 0) a1,
               coalesce(sum(rem) filter (where rem > 0 and age between 31 and 60), 0) a2, coalesce(sum(rem) filter (where rem > 0 and age between 61 and 90), 0) a3,
               coalesce(sum(rem) filter (where rem > 0 and age > 90), 0) a4 from d group by b),
  al as (select coalesce(l.branch_id, '00000000-0000-0000-0000-000000000000'::uuid) b, -sum(l.debit - l.credit) bef
           from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
          where l.company_id = p_company and l.account_code = '1290' and e.date <= p_date group by 1)
  select nullif(coalesce(k.b, al.b), '00000000-0000-0000-0000-000000000000'::uuid), coalesce(k.nd, 0), coalesce(k.a1, 0), coalesce(k.a2, 0), coalesce(k.a3, 0), coalesce(k.a4, 0),
         coalesce(k.nd, 0) * coalesce((p_rt->>'nd')::numeric, 0) / 100 + coalesce(k.a1, 0) * coalesce((p_rt->>'a1')::numeric, 0) / 100
             + coalesce(k.a2, 0) * coalesce((p_rt->>'a2')::numeric, 0) / 100 + coalesce(k.a3, 0) * coalesce((p_rt->>'a3')::numeric, 0) / 100
             + coalesce(k.a4, 0) * coalesce((p_rt->>'a4')::numeric, 0) / 100,   -- not rounded: the company total is rounded once
         round(coalesce(al.bef, 0), 2)
    from k full join al on al.b = k.b
$$;
revoke all on function public.ecl_by_branch(uuid, date, jsonb) from public, anon, authenticated;

create or replace function public.ecl_preview(p_company uuid, p_date date, p_rates jsonb default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare rt jsonb; b record; sc uuid[];
begin
  perform public.require_fin(p_company, 'reports');
  rt := coalesce(p_rates, (select ecl_rates from public.companies where id = p_company));
  if exists(select 1 from jsonb_each_text(rt) x where x.key not in ('nd','a1','a2','a3','a4') or x.value::numeric < 0 or x.value::numeric > 100) then raise exception 'النسب بين 0 و 100'; end if;
  sc := public.jl_scope(p_company);
  select coalesce(sum(x.nd), 0) nd, coalesce(sum(x.a1), 0) a1, coalesce(sum(x.a2), 0) a2, coalesce(sum(x.a3), 0) a3, coalesce(sum(x.a4), 0) a4,
         round(coalesce(sum(x.req), 0), 2) req, coalesce(sum(x.bef), 0) bef into b
    from public.ecl_by_branch(p_company, p_date, rt) x where sc is null or coalesce(x.br = any(sc), false);
  return jsonb_build_object('rates', rt, 'buckets', jsonb_build_object('nd', b.nd, 'a1', b.a1, 'a2', b.a2, 'a3', b.a3, 'a4', b.a4), 'required', b.req, 'before', b.bef, 'adj', b.req - b.bef);
end $$;

create or replace function public.ecl_post(p_company uuid, p_date date, p_rates jsonb default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare x jsonb; a numeric; jid uuid; vid uuid := gen_random_uuid(); ls jsonb;
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  if p_date is null or p_date > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if exists(select 1 from public.ecl_runs where company_id = p_company and date = p_date) then raise exception 'سُجّل المخصص في هذا التاريخ'; end if;
  perform public.ensure_cfo_accounts(p_company);
  x := public.ecl_preview(p_company, p_date, p_rates); a := (x->>'adj')::numeric;
  -- each branch's requirement rounded, the rounding left over on the branch with the largest one, so the branches add up to the total
  select coalesce(jsonb_agg(v.y), '[]'::jsonb) into ls from (
    select z.br, z.bef, z.rq + case when z.k = 1 then round(sum(z.raw) over (), 2) - sum(z.rq) over () else 0 end req
      from (select q.br, q.bef, q.req raw, round(q.req, 2) rq, row_number() over (order by q.req desc, q.br) k from public.ecl_by_branch(p_company, p_date, x->'rates') q) z) s
    cross join lateral (values (case when s.req > s.bef then jsonb_build_object('a', '5961', 'd', s.req - s.bef, 'br', s.br) else jsonb_build_object('a', '1290', 'd', s.bef - s.req, 'br', s.br) end),
                               (case when s.req > s.bef then jsonb_build_object('a', '1290', 'c', s.req - s.bef, 'br', s.br) else jsonb_build_object('a', '5961', 'c', s.bef - s.req, 'br', s.br) end)) v(y)
   where s.req <> s.bef;
  if jsonb_array_length(ls) = 0 then raise exception 'المخصص مطابق للمطلوب، لا فرق يُسجّل'; end if;
  if p_rates is not null then update public.companies set ecl_rates = p_rates where id = p_company; end if;
  jid := public.post_journal(p_company, p_date, 'مخصص خسائر الائتمان المتوقعة ' || p_date, 'ecl', vid, ls);
  insert into public.ecl_runs(id, company_id, date, rates, buckets, required, before, adj, entry_id) values (vid, p_company, p_date, x->'rates', x->'buckets', (x->>'required')::numeric, (x->>'before')::numeric, a, jid);
  return vid;
end $$;

-- allocation: the source centre's balance leaves each branch it sits in; the targets take their centres' branches
create or replace function public.alloc_run(p_company uuid, p_rule uuid, p_month date) returns numeric
language plpgsql security definer set search_path = public as $$
declare r public.alloc_rules; ms date := date_trunc('month', p_month)::date; me date; amt numeric; left_amt numeric; t jsonb; i int := 0; n int; sh numeric; lines jsonb; jid uuid;
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  select * into r from public.alloc_rules where id = p_rule and company_id = p_company;
  if not found then raise exception 'القاعدة غير موجودة'; end if;
  if exists(select 1 from public.alloc_runs where rule_id = p_rule and period = ms) then raise exception 'وُزّع هذا الشهر'; end if;
  me := (ms + interval '1 month - 1 day')::date;
  select round(coalesce(sum(l.debit - l.credit), 0), 2) into amt from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.company_id = p_company and l.account_code = r.account_code and l.cost_center_id is not distinct from r.source_cc and e.date between ms and me and e.source <> 'allocation';
  if amt <= 0 then raise exception 'لا يوجد مبلغ لتوزيعه في هذا الشهر'; end if;
  select coalesce(jsonb_agg(case when s.v >= 0 then jsonb_build_object('a', r.account_code, 'c', s.v, 'cc', r.source_cc, 'br', s.br)
                                 else jsonb_build_object('a', r.account_code, 'd', -s.v, 'cc', r.source_cc, 'br', s.br) end), '[]'::jsonb) into lines
    from (select l.branch_id br, sum(l.debit - l.credit) v from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
           where l.company_id = p_company and l.account_code = r.account_code and l.cost_center_id is not distinct from r.source_cc and e.date between ms and me and e.source <> 'allocation'
           group by l.branch_id having sum(l.debit - l.credit) <> 0) s;
  n := jsonb_array_length(r.targets); left_amt := amt;
  for t in select * from jsonb_array_elements(r.targets) loop
    i := i + 1; sh := case when i = n then left_amt else round(amt * (t->>'pct')::numeric / 100, 2) end; left_amt := left_amt - sh;
    lines := lines || jsonb_build_array(jsonb_build_object('a', r.account_code, 'd', sh, 'cc', (t->>'cc')::uuid));
  end loop;
  jid := public.post_journal(p_company, me, 'توزيع ' || r.name || ' — ' || to_char(ms, 'YYYY-MM'), 'allocation', r.id, lines);
  insert into public.alloc_runs(rule_id, period, amount, entry_id) values (p_rule, ms, amt, jid);
  return amt;
end $$;

-- manual entries and drafts: a branch named on a line belongs to the company; a limited member gives each line one of his branches
create or replace function public.jd_check(p_company uuid, p_lines jsonb) returns void
language plpgsql stable security definer set search_path = public as $$
declare d numeric; c numeric; sc uuid[];
begin
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) < 2 then raise exception 'القيد سطران على الأقل'; end if;
  select sum(round(coalesce((x->>'d')::numeric, 0), 2)), sum(round(coalesce((x->>'c')::numeric, 0), 2)) into d, c from jsonb_array_elements(p_lines) x;
  if d <> c or d = 0 then raise exception 'القيد غير متوازن (مدين % / دائن %)', d, c; end if;
  if exists(select 1 from jsonb_array_elements(p_lines) x where not exists(select 1 from public.accounts a where a.company_id = p_company and a.code = x->>'a' and not a.is_header)) then
    raise exception 'حساب غير موجود أو رئيسي في القيد'; end if;
  if exists(select 1 from jsonb_array_elements(p_lines) x where nullif(x->>'br', '') is not null
              and not exists(select 1 from public.branches b where b.id = (x->>'br')::uuid and b.company_id = p_company)) then
    raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  sc := case when (select auth.uid()) is null then null else public.branch_scope(p_company) end;
  if sc is not null and exists(select 1 from jsonb_array_elements(p_lines) x where not coalesce(nullif(x->>'br', '')::uuid = any(sc), false)) then
    raise exception 'اختر لكل سطر فرعا من فروعك' using errcode = '42501'; end if;
end $$;

-- due drafts: reversals copy each line's branch; a member limited to branches runs only the drafts that are wholly his
create or replace function public.jd_run_due(p_company uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare j public.journal_drafts; jid uuid; n int := 0; sc uuid[];
begin
  perform public.require_fin(p_company, 'jepost');
  sc := case when (select auth.uid()) is null then null else public.branch_scope(p_company) end;
  for j in select * from public.journal_drafts d where d.company_id = p_company and d.status in ('posted','recurring') and d.reverse_on is not null and d.reverse_on <= current_date and d.reversed_entry is null and d.entry_id is not null
             and (sc is null or not exists(select 1 from public.journal_lines x where x.entry_id = d.entry_id and not coalesce(x.branch_id = any(sc), false))) loop
    jid := public.post_journal(p_company, j.reverse_on, 'عكس آلي — ' || j.memo, 'reversal', null,
      (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'cc', cost_center_id, 'br', branch_id)) from public.journal_lines where entry_id = j.entry_id), j.entry_id);
    update public.journal_drafts set reversed_entry = jid where id = j.id; n := n + 1;
  end loop;
  for j in select * from public.journal_drafts d where d.company_id = p_company and d.status = 'recurring' and d.next_run is not null and d.next_run <= current_date
             and (sc is null or not exists(select 1 from jsonb_array_elements(d.lines) x where not coalesce(nullif(x->>'br', '')::uuid = any(sc), false))) order by d.next_run loop
    while j.next_run <= current_date loop
      perform public.post_journal(p_company, j.next_run, j.memo || ' — ' || to_char(j.next_run, 'YYYY-MM'), 'manual', j.id, j.lines);
      j.next_run := (j.next_run + make_interval(months => j.recur_months))::date; n := n + 1;
    end loop;
    update public.journal_drafts set next_run = j.next_run where id = j.id;
  end loop;
  return n;
end $$;

-- reversing a manual entry: the lines keep their branches; a limited member reverses only an entry wholly in his branches
create or replace function public.reverse_journal(p_entry uuid, p_date date default current_date) returns uuid
language plpgsql security definer set search_path = public as $$
declare j public.journal_entries; sc uuid[];
begin
  select * into j from public.journal_entries where id = p_entry for update;
  if not found then raise exception 'القيد غير موجود'; end if;
  perform public.require_fin(j.company_id, 'jepost');
  if j.source <> 'manual' then raise exception 'القيود الآلية تُعكس بإلغاء مستندها'; end if;
  if exists(select 1 from public.journal_entries where reverses = p_entry) then raise exception 'القيد معكوس مسبقاً'; end if;
  sc := public.branch_scope(j.company_id);
  if sc is not null and exists(select 1 from public.journal_lines x where x.entry_id = p_entry and not coalesce(x.branch_id = any(sc), false)) then
    raise exception 'اختر لكل سطر فرعا من فروعك' using errcode = '42501'; end if;
  return public.post_journal(j.company_id, p_date, 'عكس ' || j.no || ' — ' || j.memo, 'reversal', null,
    (select jsonb_agg(jsonb_build_object('a', l.account_code, 'd', l.credit, 'c', l.debit, 'cc', l.cost_center_id, 'br', l.branch_id)
        || case when x.line_id is null then '{}'::jsonb else jsonb_build_object('dims', jsonb_strip_nulls(jsonb_build_object('1', x.d1, '2', x.d2, '3', x.d3, '4', x.d4, '5', x.d5,
             '6', x.d6, '7', x.d7, '8', x.d8, '9', x.d9, '10', x.d10))) end order by l.id)
     from public.journal_lines l left join public.journal_line_dims x on x.line_id = l.id where l.entry_id = p_entry), p_entry);
end $$;

-- bank statement matching: an entry split by branch (salaries) matches the bank line by its total on the account
create or replace function public.bank_suggest(p_company uuid, p_account text)
returns table(line_id uuid, day date, description text, ref text, amount numeric, jl_id bigint, jl_date date, jl_memo text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);
  return query
  select b.id, b.day, b.description, b.ref, b.amount, m.lid, m.d, m.memo
    from public.bank_lines b
    left join lateral (select l.id lid, e.date d, e.memo from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                        where l.company_id = p_company and l.account_code = p_account
                          and e.date between b.day - 5 and b.day + 5
                          and ((round(l.debit - l.credit, 2) = b.amount and not exists(select 1 from public.bank_lines x where x.journal_line_id = l.id))
                            or (l.id = (select min(y.id) from public.journal_lines y where y.entry_id = l.entry_id and y.account_code = p_account)
                                and (select round(sum(y.debit - y.credit), 2) from public.journal_lines y where y.entry_id = l.entry_id and y.account_code = p_account) = b.amount
                                and not exists(select 1 from public.bank_lines x join public.journal_lines y on y.id = x.journal_line_id where y.entry_id = l.entry_id and y.account_code = p_account)))
                        order by abs(e.date - b.day), l.id limit 1) m on true
   where b.company_id = p_company and b.account_code = p_account and b.status = 'open' order by b.day, b.amount;
end $$;

create or replace function public.bank_match(p_lines jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare r jsonb; b public.bank_lines; l public.journal_lines; n int := 0;
begin
  for r in select * from jsonb_array_elements(p_lines) loop
    select * into b from public.bank_lines where id = (r->>'line')::uuid for update;
    if not found then continue; end if;
    perform public.require_fin(b.company_id, 'je');
    perform public.need_all_branches(b.company_id);
    select * into l from public.journal_lines where id = (r->>'jl')::bigint;
    if l.id is null or l.company_id <> b.company_id or l.account_code <> b.account_code
       or (round(l.debit - l.credit, 2) <> b.amount
           and coalesce((select round(sum(y.debit - y.credit), 2) from public.journal_lines y where y.entry_id = l.entry_id and y.account_code = l.account_code), 0) <> b.amount) then
      raise exception 'القيد لا يطابق الحركة البنكية'; end if;
    if b.status <> 'open' then continue; end if;
    update public.bank_lines set status = 'matched', journal_line_id = l.id where id = b.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------- opening balances: receivables and payables by the branch of each opening document, stock by its warehouse's ----------
create or replace function public.opening_post(p_company uuid, p_date date, p_rows jsonb, p_to_equity boolean default false) returns uuid
language plpgsql security definer set search_path = public as $$
declare bid uuid := gen_random_uuid(); r jsonb; jl jsonb := '[]'; ar numeric := 0; ap numeric := 0; inv numeric := 0; dsum numeric := 0; csum numeric := 0;
  pid uuid; it public.items; q numeric; v numeric; w uuid; acc public.accounts; amt numeric; diff numeric; n_acc int := 0; n_c int := 0; n_s int := 0; n_i int := 0; eid uuid;
  first_entry date; rb uuid; sids uuid[] := '{}'; bids uuid[] := '{}'; did uuid;
begin
  perform public.require_role(p_company, array['owner','admin','finance']);
  perform public.ensure_fin2_accounts(p_company);
  if p_date is null or p_date > current_date then raise exception 'تاريخ الأرصدة الافتتاحية لا يكون في المستقبل'; end if;
  if exists(select 1 from public.opening_batches where company_id = p_company and status = 'posted') then raise exception 'الأرصدة الافتتاحية مُدخلة مسبقاً — ألغِها أولاً لإعادة الاستيراد'; end if;
  select min(date) into first_entry from public.journal_entries j where j.company_id = p_company and j.source <> 'opening'
    and not exists(select 1 from public.opening_batches ob where ob.id = j.source_id);
  if first_entry is not null and p_date >= first_entry then raise exception 'تاريخ الأرصدة الافتتاحية يجب أن يسبق أول قيد في الدفاتر (%)', first_entry; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'الملف فارغ'; end if;
  w := public.wh_use(p_company, null);
  for r in select * from jsonb_array_elements(p_rows) loop
    -- an optional branch per row (its code or id, 0272)
    rb := null;
    if nullif(btrim(coalesce(r->>'branch', '')), '') is not null then
      select b.id into rb from public.branches b where b.company_id = p_company and (upper(b.code) = upper(btrim(r->>'branch')) or b.id::text = btrim(r->>'branch'));
      if rb is null then raise exception 'الفرع لا يخص هذه المنشأة'; end if;
    end if;
    case r->>'t'
    when 'acc' then
      select * into acc from public.accounts where company_id = p_company and code = trim(r->>'a');
      if not found or acc.is_header then raise exception 'الحساب % غير موجود أو رئيسي', r->>'a'; end if;
      if acc.code in ('1200','2100','1300') then raise exception 'رصيد الحساب % يُدخل تفصيلاً (عملاء/موردين/أصناف) لا كرقم واحد', acc.code; end if;
      if acc.type in ('rev','exp') then raise exception 'الحساب % حساب إيرادات أو مصروفات — الأرصدة الافتتاحية للميزانية فقط', acc.code; end if;
      if coalesce((r->>'d')::numeric,0) < 0 or coalesce((r->>'c')::numeric,0) < 0 then raise exception 'مبالغ سالبة في الحساب %', acc.code; end if;
      jl := jl || jsonb_build_array(jsonb_build_object('a', acc.code, 'd', round(coalesce((r->>'d')::numeric,0),2), 'c', round(coalesce((r->>'c')::numeric,0),2), 'br', rb));
      dsum := dsum + round(coalesce((r->>'d')::numeric,0),2); csum := csum + round(coalesce((r->>'c')::numeric,0),2); n_acc := n_acc + 1;
    when 'cust', 'supp' then
      amt := round((r->>'amount')::numeric, 2);
      if coalesce(amt, 0) <= 0 then raise exception 'رصيد «%» يجب أن يكون أكبر من صفر', r->>'name'; end if;
      if length(trim(coalesce(r->>'name',''))) < 2 then raise exception 'اسم الطرف مطلوب'; end if;
      select id into pid from public.parties where company_id = p_company and kind = case r->>'t' when 'cust' then 'customer' else 'supplier' end and name = trim(r->>'name') limit 1;
      if pid is null then
        insert into public.parties(company_id, kind, name) values (p_company, case r->>'t' when 'cust' then 'customer' else 'supplier' end, trim(r->>'name')) returning id into pid;
      end if;
      if r->>'t' = 'cust' then
        insert into public.sales_invoices(company_id, no, date, due_date, party_id, subtotal, vat, total, note, is_opening, branch_id)
        values (p_company, public.next_doc_no(p_company, 'OBC'), p_date, coalesce(nullif(r->>'due','')::date, p_date), pid, amt, 0, amt,
                'رصيد افتتاحي' || coalesce(' — ' || nullif(trim(r->>'ref'),''), ''), true, rb) returning id into did;
        sids := sids || did; ar := ar + amt; n_c := n_c + 1;
      else
        insert into public.purchase_bills(company_id, no, date, due_date, party_id, subtotal, vat, total, note, is_opening, branch_id)
        values (p_company, public.next_doc_no(p_company, 'OBS'), p_date, coalesce(nullif(r->>'due','')::date, p_date), pid, amt, 0, amt,
                'رصيد افتتاحي' || coalesce(' — ' || nullif(trim(r->>'ref'),''), ''), true, rb) returning id into did;
        bids := bids || did; ap := ap + amt; n_s := n_s + 1;
      end if;
    when 'item' then
      select * into it from public.items where company_id = p_company and code = trim(r->>'code') and type = 'stock';
      if not found then raise exception 'الصنف % غير موجود أو ليس مخزنياً', r->>'code'; end if;
      q := (r->>'qty')::numeric; v := round(q * (r->>'cost')::numeric, 2);
      if coalesce(q, 0) <= 0 or coalesce((r->>'cost')::numeric, -1) < 0 then raise exception 'كمية أو تكلفة الصنف % غير صحيحة', it.code; end if;
      if it.track_expiry and nullif(r->>'expiry','') is null then raise exception 'أدخل تاريخ صلاحية الصنف %', it.code; end if;
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, expiry, note)
      values (p_company, it.id, w, p_date, q, v, 'adjust', bid, nullif(r->>'expiry','')::date, 'رصيد افتتاحي');
      inv := inv + v; n_i := n_i + 1;
    else raise exception 'نوع سطر غير معروف: %', r->>'t';
    end case;
  end loop;
  if ar > 0 then
    jl := jl || (select jsonb_agg(jsonb_build_object('a', '1200', 'd', s.t, 'br', s.b)) from (select branch_id b, sum(total) t from public.sales_invoices where id = any(sids) group by branch_id) s);
    dsum := dsum + ar; end if;
  if ap > 0 then
    jl := jl || (select jsonb_agg(jsonb_build_object('a', '2100', 'c', s.t, 'br', s.b)) from (select branch_id b, sum(total) t from public.purchase_bills where id = any(bids) group by branch_id) s);
    csum := csum + ap; end if;
  if inv > 0 then jl := jl || jsonb_build_array(jsonb_build_object('a','1300','d', inv, 'br', (select x.branch_id from public.warehouses x where x.id = w))); dsum := dsum + inv; end if;
  diff := dsum - csum;
  if abs(diff) >= 0.005 then
    if not p_to_equity then raise exception 'الأرصدة غير متوازنة: المدين % والدائن % (الفرق %)', dsum, csum, diff; end if;
    jl := jl || jsonb_build_array(case when diff > 0 then jsonb_build_object('a','3900','c', diff, 'br', null) else jsonb_build_object('a','3900','d', -diff, 'br', null) end);
  end if;
  eid := public.post_journal(p_company, p_date, 'الأرصدة الافتتاحية', 'opening', bid, jl);
  insert into public.opening_batches(id, company_id, date, entry_id, summary)
  values (bid, p_company, p_date, eid, jsonb_build_object('accounts', n_acc, 'customers', n_c, 'suppliers', n_s, 'items', n_i, 'ar', ar, 'ap', ap, 'stock', inv, 'debit', dsum, 'credit', csum, 'to_equity', diff));
  return bid;
end $$;

-- ---------- the main statements: the caller's branches, and for a member who sees every branch an optional branch ----------
-- (p_branch: a branch id, or the nil uuid 00000000-0000-0000-0000-000000000000 for company-level lines only; null = everything visible)
drop function if exists public.trial_balance(uuid, date);
drop function if exists public.income_statement(uuid, date, date);
drop function if exists public.balance_sheet(uuid, date);
create or replace function public.trial_balance(p_company uuid, p_as_of date, p_branch uuid default null)
returns table(code text, name text, debit numeric, credit numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'reports');
  return query
  select a.code, a.name, greatest(sum(l.debit - l.credit), 0)::numeric, greatest(sum(l.credit - l.debit), 0)::numeric
  from public.jl_rows(p_company, p_branch) l join public.journal_entries e on e.id = l.entry_id
  join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
  where e.date <= p_as_of
  group by a.code, a.name having sum(l.debit - l.credit) <> 0 order by a.code;
end $$;

create or replace function public.income_statement(p_company uuid, p_from date, p_to date, p_branch uuid default null)
returns table(section text, code text, name text, amount numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'reports');
  return query
  with b as (
    select a.code, a.name, a.type, sum(l.credit - l.debit) cr
    from public.jl_rows(p_company, p_branch) l join public.journal_entries e on e.id = l.entry_id
    join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
    where e.date between p_from and p_to and a.type in ('rev','exp') and not (e.source = 'closing' or (e.source = 'reversal' and exists(select 1 from public.journal_entries o_cl where o_cl.id = e.reverses and o_cl.source = 'closing')))
    group by a.code, a.name, a.type having sum(l.credit - l.debit) <> 0)
  select case when b.type = 'rev' then 'revenue' when b.code = '5100' then 'cogs' else 'expense' end, b.code, b.name,
         case when b.type = 'rev' then b.cr else -b.cr end from b
  union all
  select 'net_profit', null, 'صافي الربح', coalesce(sum(b.cr),0) from b
  order by 1 desc, 2;
end $$;

create or replace function public.balance_sheet(p_company uuid, p_as_of date, p_branch uuid default null)
returns table(section text, code text, name text, amount numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'reports');
  return query
  with b as (
    select a.code, a.name, a.type, sum(l.debit - l.credit) dr
    from public.jl_rows(p_company, p_branch) l join public.journal_entries e on e.id = l.entry_id
    join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
    where e.date <= p_as_of
    group by a.code, a.name, a.type)
  select b.type, b.code, b.name, case when b.type = 'asset' then b.dr else -b.dr end from b where b.type in ('asset','liab','equity') and b.dr <> 0
  union all
  select 'equity', null, 'أرباح (خسائر) الفترة غير المقفلة', coalesce(-sum(b.dr) filter (where b.type in ('rev','exp')), 0) from b
  order by 1, 2 nulls last;
end $$;
revoke all on function public.trial_balance(uuid, date, uuid), public.income_statement(uuid, date, date, uuid), public.balance_sheet(uuid, date, uuid) from public, anon;
grant execute on function public.trial_balance(uuid, date, uuid), public.income_statement(uuid, date, date, uuid), public.balance_sheet(uuid, date, uuid) to authenticated;

-- results by branch: revenue and expense from the branch on each line (it was the branch's cost centre); a limited member sees his branches
create or replace function public.branch_summary(p_company uuid, p_from date, p_to date)
returns table(branch_id uuid, code text, name text, name_en text, sales numeric, sales_n bigint, collected numeric, purchases numeric, payroll numeric, headcount bigint, revenue numeric, expense numeric, profit numeric)
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[];
begin
  perform public.require_fin(p_company, 'reports');
  if p_from is null or p_to is null or p_to < p_from then raise exception 'تحقق من التواريخ'; end if;
  sc := public.jl_scope(p_company);
  return query
  with b as (select x.id, x.code, x.name, x.name_en, x.is_main from public.branches x where x.company_id = p_company and (sc is null or x.id = any(sc))
             union all select null::uuid, '—', 'بلا فرع', 'No branch', false where sc is null),
  gl as (select l.branch_id br, sum(l.credit - l.debit) filter (where a.type = 'rev') rev, sum(l.debit - l.credit) filter (where a.type = 'exp') exp
           from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
          where e.date between p_from and p_to and a.type in ('rev','exp')
            and not (e.source = 'closing' or (e.source = 'reversal' and exists(select 1 from public.journal_entries o_cl where o_cl.id = e.reverses and o_cl.source = 'closing')))
          group by l.branch_id)
  select b.id, b.code, b.name, b.name_en,
    coalesce((select sum(s.total) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date between p_from and p_to and s.branch_id is not distinct from b.id), 0),
    (select count(*) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date between p_from and p_to and s.branch_id is not distinct from b.id),
    coalesce((select sum(p.amount) from public.payments p where p.company_id = p_company and p.direction = 'in' and p.date between p_from and p_to and p.branch_id is not distinct from b.id), 0),
    coalesce((select sum(x.total) from public.purchase_bills x where x.company_id = p_company and x.status = 'posted' and not x.is_opening and x.date between p_from and p_to and x.branch_id is not distinct from b.id), 0),
    coalesce((select sum(l.gross + l.employer_gosi) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id join public.employees e on e.id = l.employee_id
               where r.company_id = p_company and make_date(r.year, r.month, 1) between date_trunc('month', p_from)::date and p_to and e.branch_id is not distinct from b.id), 0),
    (select count(*) from public.employees e where e.company_id = p_company and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to) and e.branch_id is not distinct from b.id),
    coalesce((select g.rev from gl g where g.br is not distinct from b.id), 0),
    coalesce((select g.exp from gl g where g.br is not distinct from b.id), 0),
    coalesce((select g.rev from gl g where g.br is not distinct from b.id), 0) - coalesce((select g.exp from gl g where g.br is not distinct from b.id), 0)
  from b order by b.is_main desc, b.id is null, b.code;
end $$;

-- ---------- receivables, payables and VAT from the documents: a limited member sees his branches' documents ----------
create or replace function public.aging(p_company uuid, p_kind text, p_as_of date)
returns table(party_id uuid, party text, not_due numeric, d1_30 numeric, d31_60 numeric, d61_90 numeric, d90_plus numeric, unallocated numeric, net numeric)
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[];
begin
  perform public.require_fin(p_company, case p_kind when 'sales' then 'sales' else 'purch' end);
  sc := public.jl_scope(p_company);
  return query
  with docs as (
    select i.party_id pid, i.due_date due, i.total - public.paid_on(i.id) rem from public.sales_invoices i
     where p_kind = 'sales' and i.company_id = p_company and i.status = 'posted' and i.date <= p_as_of and (sc is null or coalesce(i.branch_id = any(sc), false))
    union all
    select b.party_id, b.due_date, b.total - public.paid_on(b.id) from public.purchase_bills b
     where p_kind = 'purchase' and b.company_id = p_company and b.status = 'posted' and b.date <= p_as_of and (sc is null or coalesce(b.branch_id = any(sc), false))),
  un as (
    select y.party_id pid, sum(y.amount) amt from public.payments y
     where y.company_id = p_company and y.invoice_id is null and y.bill_id is null and y.date <= p_as_of
       and y.direction = case p_kind when 'sales' then 'in' else 'out' end and (sc is null or coalesce(y.branch_id = any(sc), false)) group by y.party_id),
  agg as (
    select d.pid,
      sum(d.rem) filter (where d.rem > 0 and p_as_of - d.due <= 0) nd,
      sum(d.rem) filter (where d.rem > 0 and p_as_of - d.due between 1 and 30) a1,
      sum(d.rem) filter (where d.rem > 0 and p_as_of - d.due between 31 and 60) a2,
      sum(d.rem) filter (where d.rem > 0 and p_as_of - d.due between 61 and 90) a3,
      sum(d.rem) filter (where d.rem > 0 and p_as_of - d.due > 90) a4,
      -sum(d.rem) filter (where d.rem < 0) cr
    from docs d group by d.pid)
  select p.id, p.name, coalesce(a.nd,0), coalesce(a.a1,0), coalesce(a.a2,0), coalesce(a.a3,0), coalesce(a.a4,0),
         coalesce(a.cr,0) + coalesce(u.amt,0),
         coalesce(a.nd,0)+coalesce(a.a1,0)+coalesce(a.a2,0)+coalesce(a.a3,0)+coalesce(a.a4,0) - coalesce(a.cr,0) - coalesce(u.amt,0)
  from public.parties p left join agg a on a.pid = p.id left join un u on u.pid = p.id
  where p.company_id = p_company and p.kind = case p_kind when 'sales' then 'customer' else 'supplier' end
    and (a.pid is not null or u.pid is not null)
  order by 9 desc;
end $$;

create or replace function public.party_statement(p_party uuid, p_from date, p_to date)
returns table(d date, kind text, no text, ref text, debit numeric, credit numeric, balance numeric, doc_id uuid)
language plpgsql stable security definer set search_path = public as $$
declare p public.parties; cust boolean; ob numeric; sc uuid[];
begin
  select * into p from public.parties where id = p_party;
  if not found then raise exception 'الطرف غير موجود'; end if;
  perform public.require_fin(p.company_id, case p.kind when 'customer' then 'sales' else 'purch' end);
  if p_from is null or p_to is null or p_to < p_from then raise exception 'حدد الفترة'; end if;
  cust := p.kind = 'customer';
  sc := public.jl_scope(p.company_id);
  return query
  with mv as (
    select i.date dd, case when i.is_opening then 'opening' else 'invoice' end k, i.no n, coalesce(i.note, '') r, i.total dr, 0::numeric cr, i.id x, i.created_at t
      from public.sales_invoices i where cust and i.party_id = p.id and i.status <> 'void' and (sc is null or coalesce(i.branch_id = any(sc), false))
    union all
    select b.date, case when b.is_opening then 'opening' else 'bill' end, b.no, coalesce(b.supplier_ref, ''), 0, b.total, b.id, b.created_at
      from public.purchase_bills b where not cust and b.party_id = p.id and b.status <> 'void' and (sc is null or coalesce(b.branch_id = any(sc), false))
    union all
    select y.date, case when y.direction = 'in' then 'receipt' else 'payment' end, y.no, coalesce(y.note, ''),
           case when y.direction = 'out' then y.amount else 0 end, case when y.direction = 'in' then y.amount else 0 end, y.id, y.created_at
      from public.payments y where y.party_id = p.id and (sc is null or coalesce(y.branch_id = any(sc), false))
    union all
    select c.date, case when c.kind = 'sales' then 'credit_note' else 'debit_note' end, c.no, c.reason,
           case when c.kind = 'purchase' then c.total else 0 end, case when c.kind = 'sales' then c.total else 0 end, c.id, c.created_at
      from public.credit_notes c left join public.sales_invoices ci on ci.id = c.doc_id left join public.purchase_bills cb on cb.id = c.doc_id
     where c.party_id = p.id and (sc is null or coalesce(coalesce(ci.branch_id, cb.branch_id) = any(sc), false))),
  sgn as (select *, case when cust then dr - cr else cr - dr end s from mv)
  select p_from, 'opening_balance'::text, null::text, null::text,
         case when cust then greatest(o.v, 0) else greatest(-o.v, 0) end, case when cust then greatest(-o.v, 0) else greatest(o.v, 0) end, o.v, null::uuid
    from (select coalesce(sum(s), 0) v from sgn where dd < p_from) o
  union all
  select * from (
    select x.dd, x.k, x.n, x.r, x.dr, x.cr,
           (select coalesce(sum(s), 0) from sgn where dd < p_from) + sum(x.s) over (order by x.dd, x.t, x.n rows unbounded preceding), x.x
      from sgn x where x.dd between p_from and p_to order by x.dd, x.t, x.n) z;
end $$;

create or replace function public.vat_summary(p_company uuid, p_from date, p_to date)
returns table(sales_taxable numeric, sales_zero numeric, output_vat numeric, purchases_taxable numeric, purchases_zero numeric, input_vat numeric, net_vat numeric)
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[];
begin
  perform public.require_fin(p_company, 'vat');
  sc := public.jl_scope(p_company);
  return query
  with s as (select coalesce(sum(l.amount) filter (where l.vat_rate > 0),0) t, coalesce(sum(l.amount) filter (where l.vat_rate = 0),0) z, coalesce(sum(l.vat),0) v
             from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id
             where i.company_id = p_company and i.status = 'posted' and i.date between p_from and p_to and (sc is null or coalesce(i.branch_id = any(sc), false))),
       p as (select coalesce(sum(l.amount) filter (where l.vat_rate > 0),0) t, coalesce(sum(l.amount) filter (where l.vat_rate = 0),0) z, coalesce(sum(l.vat),0) v
             from public.purchase_bill_lines l join public.purchase_bills b on b.id = l.bill_id
             where b.company_id = p_company and b.status = 'posted' and b.date between p_from and p_to and (sc is null or coalesce(b.branch_id = any(sc), false))),
       pc as (select coalesce(sum((x->>'amount')::numeric), 0) t, coalesce(sum((x->>'vat')::numeric), 0) v
             from public.petty_claims c join public.petty_funds f on f.id = c.fund_id left join public.employees e on e.id = f.employee_id cross join lateral jsonb_array_elements(c.lines) x
             where c.company_id = p_company and c.status = 'approved' and c.date between p_from and p_to and coalesce((x->>'vat')::numeric, 0) > 0
               and (sc is null or coalesce(e.branch_id = any(sc), false))),
       cs as (select coalesce(sum(l.amount) filter (where l.vat_rate > 0),0) t, coalesce(sum(l.amount) filter (where l.vat_rate = 0),0) z, coalesce(sum(l.vat),0) v
             from public.credit_note_lines l join public.credit_notes n on n.id = l.note_id left join public.sales_invoices i on i.id = n.doc_id
             where n.company_id = p_company and n.kind = 'sales' and n.date between p_from and p_to and (sc is null or coalesce(i.branch_id = any(sc), false))),
       cp as (select coalesce(sum(l.amount) filter (where l.vat_rate > 0),0) t, coalesce(sum(l.amount) filter (where l.vat_rate = 0),0) z, coalesce(sum(l.vat),0) v
             from public.credit_note_lines l join public.credit_notes n on n.id = l.note_id left join public.purchase_bills b on b.id = n.doc_id
             where n.company_id = p_company and n.kind = 'purchase' and n.date between p_from and p_to and (sc is null or coalesce(b.branch_id = any(sc), false)))
  select s.t - cs.t, s.z - cs.z, s.v - cs.v, p.t + pc.t - cp.t, p.z - cp.z, p.v + pc.v - cp.v, (s.v - cs.v) - (p.v + pc.v - cp.v) from s, p, pc, cs, cp;
end $$;

create or replace function public.vat_docs(p_company uuid, p_from date, p_to date, p_box text)
returns table(kind text, id uuid, doc_id uuid, no text, date date, party text, amount numeric, vat numeric)
language plpgsql stable security definer set search_path = public as $$
declare z boolean := p_box like '%zero'; s boolean := p_box like 'sales%'; sc uuid[];
begin
  perform public.require_fin(p_company, 'vat');
  if p_box not in ('sales','sales_zero','purch','purch_zero') then raise exception 'خانة غير معروفة'; end if;
  sc := public.jl_scope(p_company);
  return query
  select x.kind, x.id, x.doc_id, x.no, x.date, coalesce(p.name, x.who), x.amount, x.vat from (
    select case when i.doc_type = 'debit' then 'debit' else 'invoice' end kind, i.id, i.id doc_id, i.no, i.date, i.party_id, null::text who,
           sum(l.amount) amount, sum(l.vat) vat
      from public.sales_invoices i join public.sales_invoice_lines l on l.invoice_id = i.id
     where s and i.company_id = p_company and i.status = 'posted' and i.date between p_from and p_to and (l.vat_rate = 0) = z
       and (sc is null or coalesce(i.branch_id = any(sc), false)) group by i.id
    union all
    select 'bill', b.id, b.id, coalesce(b.supplier_ref, b.no), b.date, b.party_id, null, sum(l.amount), sum(l.vat)
      from public.purchase_bills b join public.purchase_bill_lines l on l.bill_id = b.id
     where not s and b.company_id = p_company and b.status = 'posted' and b.date between p_from and p_to and (l.vat_rate = 0) = z
       and (sc is null or coalesce(b.branch_id = any(sc), false)) group by b.id
    union all
    select 'petty', c.id, c.id, c.no, c.date, null::uuid, (select e.full_name from public.petty_funds f join public.employees e on e.id = f.employee_id where f.id = c.fund_id),
           sum((x->>'amount')::numeric), sum((x->>'vat')::numeric)
      from public.petty_claims c cross join lateral jsonb_array_elements(c.lines) x
     where p_box = 'purch' and c.company_id = p_company and c.status = 'approved' and c.date between p_from and p_to and coalesce((x->>'vat')::numeric, 0) > 0
       and (sc is null or coalesce((select e.branch_id from public.petty_funds f join public.employees e on e.id = f.employee_id where f.id = c.fund_id) = any(sc), false))
     group by c.id
    union all
    select 'credit', n.id, n.doc_id, n.no, n.date, n.party_id, null, -sum(l.amount), -sum(l.vat)
      from public.credit_notes n join public.credit_note_lines l on l.note_id = n.id
      left join public.sales_invoices ni on ni.id = n.doc_id left join public.purchase_bills nb on nb.id = n.doc_id
     where n.company_id = p_company and n.kind = case when s then 'sales' else 'purchase' end and n.date between p_from and p_to and (l.vat_rate = 0) = z
       and (sc is null or coalesce(coalesce(ni.branch_id, nb.branch_id) = any(sc), false)) group by n.id
  ) x left join public.parties p on p.id = x.party_id
  order by x.date, x.no;
end $$;

-- ---------- every other report and run that reads the lines (definitions of 0271 and before, changed only where they read journal_lines) ----------
CREATE OR REPLACE FUNCTION public.account_ledger(p_company uuid, p_code text, p_from date, p_to date)
 RETURNS TABLE(date date, no text, memo text, debit numeric, credit numeric, balance numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare sgn int;
begin
  perform public.require_fin(p_company, 'ledger');
  select case when type in ('asset','exp') then 1 else -1 end into sgn from public.accounts where company_id = p_company and code = p_code;
  return query
  with op as (select coalesce(sum(l.debit - l.credit),0) * sgn v from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
              where l.company_id = p_company and l.account_code = p_code and e.date < p_from),
       mv as (select e.date, e.no, e.memo, l.debit, l.credit, e.created_at, l.id from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
              where l.company_id = p_company and l.account_code = p_code and e.date between p_from and p_to)
  select x.date, x.no, x.memo, x.debit, x.credit, x.balance from (
    select null::date date, null::text no, 'رصيد أول المدة'::text memo, null::numeric debit, null::numeric credit, (select v from op) balance, 0 k, null::timestamptz ts, 0::bigint lid
    union all
    select mv.date, mv.no, mv.memo, mv.debit, mv.credit,
           (select v from op) + sum((mv.debit - mv.credit) * sgn) over (order by mv.date, mv.created_at, mv.id), 1, mv.created_at, mv.id
    from mv) x
  order by x.k, x.date, x.ts, x.lid;
end $function$;

CREATE OR REPLACE FUNCTION public.an_balance(p_company uuid, p_codes text[], p_on date)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
   where l.company_id = p_company and l.account_code = any(p_codes) and j.date <= p_on
$function$;

CREATE OR REPLACE FUNCTION public.an_pl(p_company uuid, p_from date, p_to date)
 RETURNS TABLE(revenue numeric, expenses numeric, cogs numeric, payroll numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(sum(l.credit - l.debit) filter (where a.type = 'rev'), 0),
         coalesce(sum(l.debit - l.credit) filter (where a.type = 'exp'), 0),
         coalesce(sum(l.debit - l.credit) filter (where a.code = '5100'), 0),
         coalesce(sum(l.debit - l.credit) filter (where a.code in ('5200','5210')), 0)
    from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
    join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where l.company_id = p_company and j.date between p_from and p_to and not (j.source = 'closing' or (j.source = 'reversal' and exists(select 1 from public.journal_entries o_cl where o_cl.id = j.reverses and o_cl.source = 'closing')))
$function$;

CREATE OR REPLACE FUNCTION public.budget_report(p_company uuid, p_year integer, p_cc uuid, p_to_month integer)
 RETURNS TABLE(code text, name text, type text, budget numeric, actual numeric, variance numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare tm int := least(greatest(coalesce(p_to_month, 12), 1), 12);
begin
  perform public.require_fin(p_company, 'reports');
  return query
  with b as (select bu.account_code, (select sum(v) from unnest(bu.months[1:tm]) v) amt from public.budgets bu
             where bu.company_id = p_company and bu.year = p_year and bu.cost_center_id is not distinct from p_cc),
       ac as (select l.account_code, sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end) amt
              from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
              where l.company_id = p_company and a.type in ('rev','exp') and e.date between make_date(p_year, 1, 1) and (make_date(p_year, tm, 1) + interval '1 month' - interval '1 day')::date
                and (p_cc is null or l.cost_center_id = p_cc) and not (e.source = 'closing' or (e.source = 'reversal' and exists(select 1 from public.journal_entries o_cl where o_cl.id = e.reverses and o_cl.source = 'closing'))) group by l.account_code)
  select a.code, a.name, a.type, coalesce(b.amt, 0)::numeric, coalesce(ac.amt, 0)::numeric,
         (case when a.type = 'rev' then coalesce(ac.amt, 0) - coalesce(b.amt, 0) else coalesce(b.amt, 0) - coalesce(ac.amt, 0) end)::numeric
  from public.accounts a left join b on b.account_code = a.code left join ac on ac.account_code = a.code
  where a.company_id = p_company and a.type in ('rev','exp') and not a.is_header and (b.amt is not null or ac.amt is not null)
  order by a.code;
end $function$;

CREATE OR REPLACE FUNCTION public.cash_flow(p_company uuid, p_from date, p_to date)
 RETURNS TABLE(section text, line text, amount numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.require_fin(p_company, 'reports');
  return query
  with cash as (select a.code from public.accounts a where a.company_id = p_company and a.parent_code = '1100' and not a.is_header),
       ent as (select l.entry_id from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
               where l.company_id = p_company and e.date between p_from and p_to and l.account_code in (select code from cash) group by l.entry_id),
       oth as (select l.account_code, a.type, a.parent_code, l.credit - l.debit amt, je.source from public.jl_rows(p_company) l join ent on ent.entry_id = l.entry_id join public.journal_entries je on je.id = l.entry_id
               join public.accounts a on a.company_id = l.company_id and a.code = l.account_code where l.account_code not in (select code from cash)),
       cls as (select case
                 when o.source = 'asset' or o.account_code = '1700' or o.parent_code = '1700' or o.account_code = '1790' then 'investing'
                 when o.type = 'equity' or (o.type = 'liab' and o.account_code >= '2600') then 'financing'
                 else 'operating' end sec,
               case
                 when o.account_code = '1200' then 'تحصيلات من العملاء'
                 when o.account_code = '2100' then 'مدفوعات للموردين'
                 when o.account_code in ('2300','2400','2500','5200','5210','1500') then 'الرواتب والمزايا والسلف'
                 when o.account_code in ('2200','1400') then 'ضريبة القيمة المضافة'
                 when o.source = 'asset' or o.account_code = '1700' or o.parent_code = '1700' or o.account_code = '1790' then 'شراء وبيع الأصول الثابتة'
                 when o.type = 'equity' then 'رأس المال والمسحوبات'
                 when o.type = 'liab' and o.account_code >= '2600' then 'القروض والتمويل'
                 when o.type = 'rev' then 'إيرادات نقدية أخرى'
                 when o.type = 'exp' then 'مصروفات تشغيلية'
                 else 'تشغيلية أخرى' end ln, o.amt from oth o)
  select '0open'::text, 'النقدية أول الفترة'::text, coalesce((select sum(l.debit - l.credit) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
           where l.company_id = p_company and e.date < p_from and l.account_code in (select code from cash)), 0)::numeric
  union all
  select case cls.sec when 'operating' then '1operating' when 'investing' then '2investing' else '3financing' end, cls.ln, sum(cls.amt)::numeric from cls group by cls.sec, cls.ln having sum(cls.amt) <> 0
  union all
  select '9close', 'النقدية آخر الفترة', coalesce((select sum(l.debit - l.credit) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
           where l.company_id = p_company and e.date <= p_to and l.account_code in (select code from cash)), 0)::numeric
  order by 1, 3 desc;
end $function$;

CREATE OR REPLACE FUNCTION public.cc_report(p_company uuid, p_from date, p_to date)
 RETURNS TABLE(cost_center_id uuid, revenue numeric, expense numeric, profit numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.require_fin(p_company, 'reports');
  return query
  select l.cost_center_id, coalesce(sum(l.credit - l.debit) filter (where a.type = 'rev'), 0)::numeric, coalesce(sum(l.debit - l.credit) filter (where a.type = 'exp'), 0)::numeric,
         (coalesce(sum(l.credit - l.debit) filter (where a.type = 'rev'), 0) - coalesce(sum(l.debit - l.credit) filter (where a.type = 'exp'), 0))::numeric
  from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
  where l.company_id = p_company and e.date between p_from and p_to and a.type in ('rev','exp') and not (e.source = 'closing' or (e.source = 'reversal' and exists(select 1 from public.journal_entries o_cl where o_cl.id = e.reverses and o_cl.source = 'closing')))
  group by l.cost_center_id order by l.cost_center_id nulls last;
end $function$;

CREATE OR REPLACE FUNCTION public.company_analytics(p_company uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r jsonb := jsonb_build_object('from', p_from, 'to', p_to);
  len int; pf date; pt date; cur record; prv record; me uuid := public.my_employee(p_company);
  exec boolean; fin boolean; hr boolean; ms date; hc_now int; hc_prev int; wh uuid[] := public.stock_wh_scope(p_company); sc uuid[] := case when auth.uid() is null then null else public.branch_scope(p_company) end;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'حدد الفترة'; end if;
  if p_to - p_from > 731 then raise exception 'الفترة لا تزيد على سنتين'; end if;
  len := p_to - p_from + 1; pt := p_from - 1; pf := pt - len + 1;
  -- whole calendar months (this month, a quarter, a year…) compare with the same number of whole months before:
  -- November 1–30 compares with October 1–31, not with October 2–31
  if extract(day from p_from) = 1 and p_to = (date_trunc('month', p_to) + interval '1 month - 1 day')::date then
    pf := (p_from - make_interval(months => ((extract(year from p_to) * 12 + extract(month from p_to)) - (extract(year from p_from) * 12 + extract(month from p_from)) + 1)::int))::date;
  end if;
  r := r || jsonb_build_object('prev_from', pf, 'prev_to', pt);
  exec := public.has_role(p_company, array['owner','admin']);
  fin := public.fin_can(p_company, 'reports');
  hr := public.has_role(p_company, array['owner','admin','hr']);

  -- ---------- executive ----------
  if exec or fin then
    select * into cur from public.an_pl(p_company, p_from, p_to);
    select * into prv from public.an_pl(p_company, pf, pt);
    select count(*) into hc_now from public.employees where company_id = p_company and hire_date <= p_to and (end_date is null or end_date >= p_to);
    r := r || jsonb_build_object('exec', jsonb_build_object(
      'revenue', cur.revenue, 'revenue_prev', prv.revenue, 'expenses', cur.expenses, 'expenses_prev', prv.expenses,
      'profit', cur.revenue - cur.expenses, 'profit_prev', prv.revenue - prv.expenses,
      'margin', case when cur.revenue > 0 then round((cur.revenue - cur.expenses) / cur.revenue * 100, 1) end,
      'gross_margin', case when cur.revenue > 0 then round((cur.revenue - cur.cogs) / cur.revenue * 100, 1) end,
      'payroll', cur.payroll, 'payroll_prev', prv.payroll,
      'payroll_ratio', case when cur.revenue > 0 then round(cur.payroll / cur.revenue * 100, 1) end,
      'cash', public.an_balance(p_company, array['1110','1120'], p_to), 'cash_prev', public.an_balance(p_company, array['1110','1120'], pt),
      'ar', public.an_balance(p_company, array['1200'], p_to), 'ap', -public.an_balance(p_company, array['2100'], p_to),
      'inventory', public.an_balance(p_company, array['1300'], p_to),
      'headcount', hc_now, 'rev_per_emp', case when hc_now > 0 then round(cur.revenue / hc_now, 2) end,
      'months', coalesce((select jsonb_agg(jsonb_build_object('m', to_char(m, 'YYYY-MM'), 'revenue', p.revenue, 'expenses', p.expenses, 'profit', p.revenue - p.expenses) order by m)
          from generate_series(date_trunc('month', p_from), date_trunc('month', p_to), interval '1 month') m
          cross join lateral public.an_pl(p_company, greatest(m::date, p_from), least((m + interval '1 month - 1 day')::date, p_to)) p), '[]')));
  end if;

  -- ---------- finance ----------
  if fin then
    r := r || jsonb_build_object('finance', jsonb_build_object(
      'expense_accounts', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'name_en', name_en, 'amount', amt) order by amt desc) from (
          select a.code, a.name, a.name_en, sum(l.debit - l.credit) amt from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
            join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
           where l.company_id = p_company and a.type = 'exp' and j.date between p_from and p_to and not (j.source = 'closing' or (j.source = 'reversal' and exists(select 1 from public.journal_entries o_cl where o_cl.id = j.reverses and o_cl.source = 'closing'))) group by 1, 2, 3 having sum(l.debit - l.credit) <> 0) q), '[]'),
      'cash_flow', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'in', i, 'out', o) order by m) from (
          select to_char(j.date, 'YYYY-MM') m, sum(l.debit) i, sum(l.credit) o from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
           where l.company_id = p_company and l.account_code in ('1110','1120') and j.date between p_from and p_to group by 1) q), '[]'),
      'ar_aging', (select jsonb_build_object('d30', coalesce(sum(o) filter (where age <= 30), 0), 'd60', coalesce(sum(o) filter (where age between 31 and 60), 0),
                    'd90', coalesce(sum(o) filter (where age between 61 and 90), 0), 'over', coalesce(sum(o) filter (where age > 90), 0))
          from (select greatest(0, s.total - coalesce((select sum(pp.amount) from public.payments pp where pp.invoice_id = s.id), 0) - coalesce((select sum(cn.total) from public.credit_notes cn where cn.doc_id = s.id), 0)) o, p_to - s.due_date age from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.date <= p_to) q where o > 0),
      'ap_aging', (select jsonb_build_object('d30', coalesce(sum(o) filter (where age <= 30), 0), 'd60', coalesce(sum(o) filter (where age between 31 and 60), 0),
                    'd90', coalesce(sum(o) filter (where age between 61 and 90), 0), 'over', coalesce(sum(o) filter (where age > 90), 0))
          from (select greatest(0, b.total - coalesce((select sum(pp.amount) from public.payments pp where pp.bill_id = b.id), 0) - coalesce((select sum(cn.total) from public.credit_notes cn where cn.doc_id = b.id), 0)) o, p_to - b.due_date age from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.date <= p_to) q where o > 0),
      'vat', (select jsonb_build_object('output', coalesce(sum(l.credit - l.debit) filter (where l.account_code = '2200'), 0), 'input', coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1400'), 0))
          from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where l.company_id = p_company and j.date between p_from and p_to)));
  end if;

  -- ---------- sales ----------
  if public.dept_can(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'total', (select coalesce(sum(subtotal), 0) from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'total_prev', (select coalesce(sum(subtotal), 0) from public.sales_invoices where company_id = p_company and status = 'posted' and date between pf and pt and (sc is null or coalesce(branch_id = any(sc), false))),
      'count', (select count(*) from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'returns', (select coalesce(sum(subtotal), 0) from public.credit_notes where company_id = p_company and kind = 'sales' and date between p_from and p_to
                   and (sc is null or doc_id in (select x.id from public.sales_invoices x where x.company_id = p_company and coalesce(x.branch_id = any(sc), false)))),
      'collected', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = 'in' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'months', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'total', t, 'n', n) order by m) from (select to_char(date, 'YYYY-MM') m, sum(subtotal) t, count(*) n
          from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false)) group by 1) q), '[]'),
      'customers', coalesce((select jsonb_agg(jsonb_build_object('name', p.name, 'name_en', p.name_en, 'total', q.t, 'n', q.n) order by q.t desc) from (
          select party_id, sum(subtotal) t, count(*) n from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))
           group by 1 order by 2 desc limit 10) q join public.parties p on p.id = q.party_id), '[]'),
      'items', coalesce((select jsonb_agg(jsonb_build_object('name', i.name, 'name_en', i.name_en, 'qty', q.qty, 'total', q.t) order by q.t desc) from (
          select l.item_id, sum(l.qty) qty, sum(l.qty * l.unit_price) t from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id
           where s.company_id = p_company and s.status = 'posted' and s.date between p_from and p_to and (sc is null or coalesce(s.branch_id = any(sc), false)) group by 1 order by 3 desc limit 10) q join public.items i on i.id = q.item_id), '[]')));
  end if;

  -- ---------- purchasing and stock ----------
  if public.dept_can(p_company, 'purch') or public.dept_can(p_company, 'stock') then
    r := r || jsonb_build_object('supply', jsonb_build_object(
      'purchases', (select coalesce(sum(subtotal), 0) from public.purchase_bills where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'purchases_prev', (select coalesce(sum(subtotal), 0) from public.purchase_bills where company_id = p_company and status = 'posted' and date between pf and pt and (sc is null or coalesce(branch_id = any(sc), false))),
      'paid', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = 'out' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'months', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'total', t) order by m) from (select to_char(date, 'YYYY-MM') m, sum(subtotal) t
          from public.purchase_bills where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false)) group by 1) q), '[]'),
      'suppliers', coalesce((select jsonb_agg(jsonb_build_object('name', p.name, 'name_en', p.name_en, 'total', q.t, 'n', q.n) order by q.t desc) from (
          select party_id, sum(subtotal) t, count(*) n from public.purchase_bills where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))
           group by 1 order by 2 desc limit 10) q join public.parties p on p.id = q.party_id), '[]'),
      'stock_value', (select coalesce(sum(m.value), 0) from public.stock_moves m where m.company_id = p_company and m.date <= p_to and (wh is null or coalesce(m.warehouse_id = any(wh), false))),
      'low_stock', coalesce((select jsonb_agg(jsonb_build_object('code', i.code, 'name', i.name, 'name_en', i.name_en, 'qty', q.qty, 'reorder', i.reorder_level) order by q.qty) from public.items i
          cross join lateral (select coalesce(sum(m.qty), 0) qty from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false))) q
         where i.company_id = p_company and i.type = 'stock' and i.reorder_level > 0 and q.qty <= i.reorder_level), '[]'),
      'slow', coalesce((select jsonb_agg(jsonb_build_object('code', i.code, 'name', i.name, 'name_en', i.name_en, 'qty', q.qty, 'value', q.v) order by q.v desc) from public.items i
          cross join lateral (select coalesce(sum(m.qty), 0) qty, coalesce(sum(m.value), 0) v from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false))) q
         where i.company_id = p_company and i.type = 'stock' and q.qty > 0
           and not exists(select 1 from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false)) and m.source = 'sale' and m.date between p_from and p_to)), '[]')));
  end if;

  -- ---------- HR ----------
  if hr or exec then
    select count(*) into hc_prev from public.employees where company_id = p_company and hire_date <= pt and (end_date is null or end_date >= pt);
    select count(*) into hc_now from public.employees where company_id = p_company and hire_date <= p_to and (end_date is null or end_date >= p_to);
    r := r || jsonb_build_object('hr', jsonb_build_object(
      'headcount', hc_now, 'headcount_start', hc_prev,
      'joiners', (select count(*) from public.employees where company_id = p_company and hire_date between p_from and p_to),
      'leavers', (select count(*) from public.employees where company_id = p_company and end_date between p_from and p_to),
      'leavers_by_reason', coalesce((select jsonb_object_agg(coalesce(end_reason, 'other'), n) from (select end_reason, count(*) n from public.employees
          where company_id = p_company and end_date between p_from and p_to group by 1) q), '{}'),
      'turnover', case when hc_now + hc_prev > 0 then round((select count(*) from public.employees where company_id = p_company and end_date between p_from and p_to)::numeric
          / ((hc_now + hc_prev) / 2.0) * 100, 1) else 0 end,
      'saudi', (select count(*) from public.employees where company_id = p_company and is_saudi and hire_date <= p_to and (end_date is null or end_date >= p_to)),
      'female', (select count(*) from public.employees where company_id = p_company and gender = 'f' and hire_date <= p_to and (end_date is null or end_date >= p_to)),
      'tenure', (select round(avg((p_to - hire_date) / 365.0), 1) from public.employees where company_id = p_company and hire_date <= p_to and (end_date is null or end_date >= p_to)),
      'leave_days', coalesce((select jsonb_object_agg(sub, d) from (select q.sub, sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)) d from public.requests q
          where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from group by 1) q), '{}'),
      'absent_days', (select coalesce(sum(l.att_absent_days + l.absence_days), 0) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
          where pr.company_id = p_company and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to),
      'late_hours', (select round(coalesce(sum(late_min), 0) / 60.0, 1) from public.attendance where company_id = p_company and day between p_from and p_to),
      'ot_hours', (select round(coalesce(sum(ot_min), 0) / 60.0, 1) from public.attendance where company_id = p_company and day between p_from and p_to)
          + (select coalesce(sum(l.overtime_hours), 0) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
              where pr.company_id = p_company and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to),
      'payroll', (select jsonb_build_object('gross', coalesce(sum(l.gross + l.arrears + l.overtime + l.bonus), 0), 'net', coalesce(sum(l.net), 0),
                    'employer_gosi', coalesce(sum(l.employer_gosi), 0), 'overtime', coalesce(sum(l.overtime), 0), 'deductions', coalesce(sum(l.gross + l.arrears + l.overtime + l.bonus - l.net), 0))
          from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
         where pr.company_id = p_company and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to)));
    -- departments
    r := r || jsonb_build_object('departments', coalesce((select jsonb_agg(x order by x->>'name') from (
      select jsonb_build_object('name', coalesce(d.name, '—'), 'name_en', d.name_en,
        'headcount', count(*) filter (where e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)),
        'saudi', count(*) filter (where e.is_saudi and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)),
        'leavers', count(*) filter (where e.end_date between p_from and p_to),
        'avg_wage', round(avg(e.basic + e.housing + e.transport) filter (where e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)), 2),
        'cost', coalesce(sum((select sum(l.gross + l.arrears + l.overtime + l.bonus + l.employer_gosi) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
              where l.employee_id = e.id and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to)), 0),
        'absent_days', coalesce(sum((select sum(l.att_absent_days + l.absence_days) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
              where l.employee_id = e.id and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to)), 0),
        'late_hours', round(coalesce(sum((select sum(a.late_min) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to)), 0) / 60.0, 1),
        'ot_hours', round(coalesce(sum((select sum(a.ot_min) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to)), 0) / 60.0, 1),
        'leave_days', coalesce(sum((select sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)) from public.requests q
              where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from)), 0)) x
      from public.employees e left join public.departments d on d.id = e.department_id
     where e.company_id = p_company and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_from)
     group by d.id, d.name, d.name_en) q), '[]'));
  end if;

  -- ---------- a manager's own team ----------
  if me is not null and exists(select 1 from public.employees where company_id = p_company and manager_id = me) then
    r := r || jsonb_build_object('team', coalesce((select jsonb_agg(jsonb_build_object('name', e.full_name, 'name_en', e.full_name_en,
        'present', (select count(*) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to),
        'late_hours', (select round(coalesce(sum(a.late_min), 0) / 60.0, 1) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to),
        'ot_hours', (select round(coalesce(sum(a.ot_min), 0) / 60.0, 1) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to),
        'leave_days', (select coalesce(sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)), 0) from public.requests q
            where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from),
        'pending', (select count(*) from public.requests q where q.employee_id = e.id and q.status = 'pending')) order by e.full_name)
      from public.employees e where e.company_id = p_company and e.manager_id = me and (e.end_date is null or e.end_date >= p_from)), '[]'));
  end if;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.dash_metric(p_company uuid, p_metric text, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f date := coalesce(p_from, date_trunc('month', current_date)::date); t date := coalesce(p_to, current_date); v numeric; r jsonb;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t < f or t - f > 1100 then raise exception 'الفترة غير صحيحة'; end if;
  if p_metric in ('sales','sales_by_month','top_customers','top_items','receivables','overdue') and not public.fin_can(p_company, 'sales') then return null; end if;
  if p_metric in ('purchases','payables') and not public.fin_can(p_company, 'purch') then return null; end if;
  if p_metric in ('collections','payments_out','cash','expenses') and not public.fin_can(p_company, 'je') then return null; end if;
  if p_metric in ('headcount','headcount_by_dept','on_leave_today','new_hires') and not (public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp')) then return null; end if;
  if p_metric in ('stock_value','low_stock') and not public.fin_can(p_company, 'stock') then return null; end if;
  if p_metric = 'open_tickets' and not public.fin_can(p_company, 'sales') then return null; end if;
  case p_metric
  when 'sales' then select coalesce(sum(subtotal), 0) into v from public.sales_invoices where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'purchases' then select coalesce(sum(subtotal), 0) into v from public.purchase_bills where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'collections' then select coalesce(sum(amount), 0) into v from public.payments where company_id = p_company and direction = 'in' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'payments_out' then select coalesce(sum(amount), 0) into v from public.payments where company_id = p_company and direction = 'out' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'receivables' then select coalesce(sum(l.debit - l.credit), 0) into v from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code = '1200';
  when 'payables' then select coalesce(sum(l.credit - l.debit), 0) into v from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code = '2100';
  when 'cash' then select coalesce(sum(l.debit - l.credit), 0) into v from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code in ('1110','1120');
  when 'expenses' then select coalesce(sum(l.debit - l.credit), 0) into v from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code like '5%' and j.date between f and t;
  when 'overdue' then select count(*) into v from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.due_date < current_date and s.total > coalesce((select sum(y.amount) from public.payments y where y.invoice_id = s.id), 0) and public.branch_ok(s.company_id, s.branch_id);
  when 'headcount' then select count(*) into v from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= current_date) and public.emp_branch_ok(p_company, e.id);
  when 'new_hires' then select count(*) into v from public.employees e where e.company_id = p_company and e.hire_date between f and t and public.emp_branch_ok(p_company, e.id);
  when 'on_leave_today' then select count(distinct q.employee_id) into v from public.requests q where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and current_date between q.from_date and q.to_date and public.emp_branch_ok(p_company, q.employee_id);
  when 'stock_value' then select coalesce(sum(m.value), 0) into v from public.stock_moves m where m.company_id = p_company and (m.warehouse_id is null and public.branch_scope(p_company) is null
    or m.warehouse_id in (select w.id from public.warehouses w where w.company_id = p_company and public.branch_ok(w.company_id, w.branch_id)));   -- one set, not a call per row
  when 'low_stock' then select count(*) into v from public.items i where i.company_id = p_company and i.type = 'stock' and i.active and i.reorder_level > 0 and (public.stock_state(i.id)).qty <= i.reorder_level;
  when 'open_tickets' then select count(*) into v from public.service_tickets where company_id = p_company and status not in ('resolved','closed');
  when 'sales_by_month' then
    select coalesce(jsonb_agg(jsonb_build_object('label', m, 'value', s) order by m), '[]') into r from (
      select to_char(date, 'YYYY-MM') m, sum(subtotal) s from public.sales_invoices
       where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id) group by 1) x;
  when 'top_customers' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', s) order by s desc), '[]') into r from (
      select p.name n, sum(i.subtotal) s from public.sales_invoices i join public.parties p on p.id = i.party_id
       where i.company_id = p_company and i.status <> 'void' and i.date between f and t and public.branch_ok(i.company_id, i.branch_id) group by 1 order by 2 desc limit 8) x;
  when 'top_items' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', s) order by s desc), '[]') into r from (
      select it.name n, sum(l.amount) s from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id join public.items it on it.id = l.item_id
       where i.company_id = p_company and i.status <> 'void' and i.date between f and t and public.branch_ok(i.company_id, i.branch_id) group by 1 order by 2 desc limit 8) x;
  when 'headcount_by_dept' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', c) order by c desc), '[]') into r from (
      select coalesce(d.name, '—') n, count(*) c from public.employees e left join public.departments d on d.id = e.department_id
       where e.company_id = p_company and (e.end_date is null or e.end_date >= current_date) and public.emp_branch_ok(p_company, e.id) group by 1) x;
  else raise exception 'مقياس غير معروف: %', p_metric;
  end case;
  return case when r is not null then jsonb_build_object('rows', r) else jsonb_build_object('value', v) end;
end $function$;

CREATE OR REPLACE FUNCTION public.dim_report(p_company uuid, p_slot integer, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not (public.fin_can(p_company, 'je') or public.fin_can(p_company, 'ledger') or public.fin_can(p_company, 'reports')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_slot not between 1 and 10 then raise exception 'بعد تحليلي غير صحيح'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('value', v, 'code', vc, 'name', vn, 'revenue', rev, 'expense', ex, 'net', rev - ex) order by vc nulls last)
    from (select (array[x.d1, x.d2, x.d3, x.d4, x.d5, x.d6, x.d7, x.d8, x.d9, x.d10])[p_slot] v,
                 max(av.code) vc, max(av.name) vn,
                 sum(case when a.type = 'rev' then l.credit - l.debit else 0 end) rev, sum(case when a.type = 'exp' then l.debit - l.credit else 0 end) ex
            from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
            left join public.journal_line_dims x on x.line_id = l.id
            left join public.analytic_values av on av.id = (array[x.d1, x.d2, x.d3, x.d4, x.d5, x.d6, x.d7, x.d8, x.d9, x.d10])[p_slot]
           where l.company_id = p_company and j.date between p_from and p_to and a.type in ('rev', 'exp')
           group by 1) z), '[]');
end $function$;

CREATE OR REPLACE FUNCTION public.fin_ratios(p_company uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b record; rv numeric; cogs numeric; ex numeric; ca numeric; cl numeric; inv numeric; cash numeric; ar numeric; ap numeric; ta numeric; tl numeric; eq numeric; days int := greatest(p_to - p_from + 1, 1); np numeric;
begin
  perform public.require_fin(p_company, 'reports');
  select
    coalesce(sum(case when a.type = 'asset' and a.code not like '17%' and a.code <> '1810' then l.debit - l.credit end), 0),
    coalesce(sum(case when a.type = 'liab' and a.code not in ('2500','2600') then l.credit - l.debit end), 0),
    coalesce(sum(case when a.code = '1300' then l.debit - l.credit end), 0),
    coalesce(sum(case when a.parent_code = '1100' then l.debit - l.credit end), 0),
    coalesce(sum(case when a.code = '1200' then l.debit - l.credit end), 0),
    coalesce(sum(case when a.code = '2100' then l.credit - l.debit end), 0),
    coalesce(sum(case when a.type = 'asset' then l.debit - l.credit end), 0),
    coalesce(sum(case when a.type = 'liab' then l.credit - l.debit end), 0),
    coalesce(sum(case when a.type in ('equity','rev') then l.credit - l.debit when a.type = 'exp' then l.credit - l.debit end), 0)
  into ca, cl, inv, cash, ar, ap, ta, tl, eq
    from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where l.company_id = p_company and e.date <= p_to;
  select coalesce(sum(case when a.type = 'rev' then l.credit - l.debit end), 0), coalesce(sum(case when a.code = '5100' then l.debit - l.credit end), 0),
         coalesce(sum(case when a.type = 'exp' then l.debit - l.credit end), 0)
    into rv, cogs, ex
    from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where l.company_id = p_company and e.date between p_from and p_to and e.source <> 'closing';
  np := rv - ex;
  return jsonb_build_object('from', p_from, 'to', p_to, 'days', days,
    'inputs', jsonb_build_object('current_assets', ca, 'current_liabilities', cl, 'inventory', inv, 'cash', cash, 'receivables', ar, 'payables', ap,
      'total_assets', ta, 'total_liabilities', tl, 'equity', eq, 'revenue', rv, 'cogs', cogs, 'expenses', ex, 'net_profit', np),
    'current', case when cl > 0 then round(ca / cl, 2) end, 'quick', case when cl > 0 then round((ca - inv) / cl, 2) end, 'cash_ratio', case when cl > 0 then round(cash / cl, 2) end,
    'gross_margin', case when rv > 0 then round((rv - cogs) / rv * 100, 1) end, 'net_margin', case when rv > 0 then round(np / rv * 100, 1) end,
    'roa', case when ta > 0 then round(np / ta * 100, 1) end, 'roe', case when eq > 0 then round(np / eq * 100, 1) end,
    'debt_to_equity', case when eq > 0 then round(tl / eq, 2) end, 'debt_ratio', case when ta > 0 then round(tl / ta * 100, 1) end,
    'dso', case when rv > 0 then round(ar / rv * days) end, 'dpo', case when cogs > 0 then round(ap / cogs * days) end,
    'inventory_turnover', case when inv > 0 then round(cogs / inv, 2) end, 'dio', case when cogs > 0 then round(inv / cogs * days) end);
end $function$;

CREATE OR REPLACE FUNCTION public.owner_report(p_company uuid, p_kind text, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a date := p_from; b date := p_to + 1; pa date; t date := public.riyadh_today(); r jsonb := '{}'; m0 date := date_trunc('month', t)::date;
        st interval; nn int; s0 date; sk text;
begin
  if p_kind not in ('week','month','quarter','half','year','custom') or p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1100 then raise exception 'فترة غير صحيحة' using errcode = '22023'; end if;
  perform set_config('waad.pr_sys', 'on', true);
  -- the previous period of the same length, and the trend: periods of the same kind going back
  st := case p_kind when 'week' then interval '7 days' when 'month' then interval '1 month' when 'quarter' then interval '3 months' when 'half' then interval '6 months' when 'year' then interval '1 year' end;
  pa := case when st is null then a - (b - a) else (a - st)::date end;
  sk := case when p_kind <> 'custom' then p_kind when b - a > 62 then 'month' else 'week' end;
  nn := case sk when 'week' then 8 when 'month' then 12 when 'quarter' then 8 when 'half' then 6 else 5 end;
  st := case sk when 'week' then interval '7 days' when 'month' then interval '1 month' when 'quarter' then interval '3 months' when 'half' then interval '6 months' else interval '1 year' end;
  s0 := case when p_kind = 'custom' then (date_trunc(case sk when 'week' then 'week' else 'month' end, p_to) - st * (nn - 1))::date else (a - st * (nn - 1))::date end;
  r := jsonb_build_object('kind', p_kind, 'step', sk, 'cur', public.period_stats(p_company, a, b), 'prev', public.period_stats(p_company, pa, a),
    'ly', case when p_kind in ('month','quarter','half','year') or (p_kind = 'custom' and b - a > 27) then public.period_stats(p_company, (a - interval '1 year')::date, (b - interval '1 year')::date) end,
    'modules', to_jsonb(array(select x from unnest(array['hr','finance','sales','purch','stock','proj']) x where public.module_on(p_company, x))));
  if public.module_on(p_company, 'finance') then
    r := r || jsonb_build_object('fin', jsonb_build_object(
      'rev', (select coalesce(sum(l.credit - l.debit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= a and e.date < b),
      'exp', (select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b),
      'rev_prev', (select coalesce(sum(l.credit - l.debit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= pa and e.date < a),
      'exp_prev', (select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= pa and e.date < a),
      'receivable', (select coalesce(sum(s.total - public.paid_on(s.id)), 0) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.total - public.paid_on(s.id) > 0.005),
      'payable_7', (select coalesce(sum(x.total - public.paid_on(x.id)), 0) from public.purchase_bills x where x.company_id = p_company and x.status = 'posted' and x.due_date < t + 7 and x.total - public.paid_on(x.id) > 0.005),
      'top_expense', (select jsonb_build_object('name', ac.name, 'amount', sum(l.debit - l.credit)) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b group by ac.name order by sum(l.debit - l.credit) desc limit 1),
      'low_week', (select (public.pr_cashflow(p_company, 13)->>'first_low_week')::int)));
  end if;
  if public.module_on(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'top_customer', (select jsonb_build_object('name', p.name, 'amount', sum(s.total)) from public.sales_invoices s join public.parties p on p.id = s.party_id
                        where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= a and s.date < b and p.name <> 'عميل نقدي' group by p.name order by sum(s.total) desc limit 1),
      'top_item', (select jsonb_build_object('name', i.name, 'qty', sum(l.qty), 'amount', sum(l.amount)) from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id join public.items i on i.id = l.item_id
                    where s.company_id = p_company and s.status = 'posted' and s.date >= a and s.date < b group by i.name order by sum(l.amount) desc limit 1),
      'new_customers', (select count(*) from public.parties where company_id = p_company and kind = 'customer' and created_at >= a and created_at < b),
      'quotes', (select count(*) from public.sales_orders where company_id = p_company and kind = 'quote' and date >= a and date < b),
      'quotes_won', (select count(*) from public.sales_orders where company_id = p_company and kind = 'quote' and status in ('accepted','converted') and date >= a and date < b),
      'pipeline', (select coalesce(sum(value), 0) from public.crm_leads where company_id = p_company and stage not in ('won','lost')),
      'leads_new', (select count(*) from public.crm_leads where company_id = p_company and created_at >= a and created_at < b),
      'stopped', (select count(*) from public.pr_buying(p_company) x where x.risk = 'high')));
  end if;
  if public.module_on(p_company, 'stock') or public.module_on(p_company, 'purch') then
    r := r || jsonb_build_object('stock', jsonb_build_object(
      'purchases', (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= a and x.date < b),
      'purchases_prev', (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= pa and x.date < a),
      'running_out', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'days', s.days_left) order by s.days_left), '[]') from (select * from public.pr_stock(p_company) x where x.days_left is not null and x.days_left <= 14 limit 5) s),
      'running_out_n', (select count(*) from public.pr_stock(p_company) x where x.days_left is not null and x.days_left <= 14),
      'slow_value', (select coalesce(sum(x.value), 0) from public.pr_stock(p_company) x where x.slow),
      'stock_value', (select coalesce(sum(x.value), 0) from public.pr_stock(p_company) x),
      'late_po', (select count(*) from public.purchase_orders o where o.company_id = p_company and o.status = 'open' and o.expected_date < t
                    and not exists(select 1 from public.goods_receipts g where g.order_id = o.id and g.status = 'posted'))));
  end if;
  if public.module_on(p_company, 'hr') then
    r := r || jsonb_build_object('hr', jsonb_build_object(
      'staff', (select count(*) from public.employees where public.rd_ok(id) and company_id = p_company and (end_date is null or end_date >= t)),
      'saudi', (select count(*) from public.employees where public.rd_ok(id) and company_id = p_company and is_saudi and (end_date is null or end_date >= t)),
      'absent_prev_month', (select coalesce(sum(pl.absence_days), 0) from public.payroll_lines pl join public.payroll_runs pr on pr.id = pl.run_id
                             where pr.company_id = p_company and make_date(pr.year, pr.month, 1) = (m0 - interval '1 month')::date),
      'payroll', (select jsonb_build_object('status', pr.status, 'net', (select sum(net) from public.payroll_lines where run_id = pr.id)) from public.payroll_runs pr
                   where pr.company_id = p_company and pr.year = extract(year from t) and pr.month = extract(month from t)),
      'attrition_high', (select count(*) from public.pr_attrition(p_company) x where x.score >= 50),
      'openings', (select count(*) from public.job_openings where company_id = p_company and status = 'open'),
      'probation_ending', (select count(*) from public.employees e where e.company_id = p_company and e.end_date is null and e.probation_end between t and t + 30),
      'expat', public.expat_digest(p_company)));   -- defined in 0169
  end if;
  if public.module_on(p_company, 'proj') then
    r := r || jsonb_build_object('proj', jsonb_build_object(
      'active', (select count(*) from public.projects where company_id = p_company and status = 'active'),
      'late', (select count(*) from public.pr_projects(p_company) x where coalesce(x.late_days, 0) > 0),
      'over', (select count(*) from public.pr_projects(p_company) x where coalesce(x.over_pct, 0) > 0),
      'hours', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= a and work_date < b),
      'hours_prev', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= pa and work_date < a)));
  end if;
  -- dashboard data: eight weeks of trends, receivables by age, the week's top lists, staff by department
  r := r || jsonb_build_object('series', (select jsonb_agg(jsonb_build_object('w', w,
      'sales', (select coalesce(sum(s.total), 0) from public.sales_invoices s where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w and s.date < we),
      'collected', (select coalesce(sum(amount), 0) from public.payments where public.rb_ok(branch_id) and company_id = p_company and direction = 'in' and date >= w and date < we),
      'paid_out', (select coalesce(sum(amount), 0) from public.payments where public.rb_ok(branch_id) and company_id = p_company and direction = 'out' and date >= w and date < we),
      'rev', (select coalesce(sum(l.credit - l.debit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= w and e.date < we),
      'exp', (select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= w and e.date < we),
      'purchases', (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= w and x.date < we),
      'present', (select count(*) from public.attendance where public.rd_ok(employee_id) and company_id = p_company and day >= w and day < we and check_in is not null),
      'late', (select count(*) from public.attendance where public.rd_ok(employee_id) and company_id = p_company and day >= w and day < we and late_min > 0),
      'hours', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= w and work_date < we)) order by w)
      from (select (s0 + st * k)::date w, (s0 + st * (k + 1))::date we from generate_series(0, nn - 1) k) ws),
    'aging', (select jsonb_build_object('current', coalesce(sum(rem) filter (where dd <= 0), 0), 'd30', coalesce(sum(rem) filter (where dd between 1 and 30), 0),
                 'd60', coalesce(sum(rem) filter (where dd between 31 and 60), 0), 'd90', coalesce(sum(rem) filter (where dd between 61 and 90), 0), 'over90', coalesce(sum(rem) filter (where dd > 90), 0))
              from (select s.total - public.paid_on(s.id) rem, t - s.due_date dd from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.total - public.paid_on(s.id) > 0.005) q),
    'top_customers', (select coalesce(jsonb_agg(x), '[]') from (select p.name, sum(s.total) amount from public.sales_invoices s join public.parties p on p.id = s.party_id
                        where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= a and s.date < b group by p.name order by 2 desc limit 5) x),
    'top_items', (select coalesce(jsonb_agg(x), '[]') from (select i.name, sum(l.qty) qty, sum(l.amount) amount from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id join public.items i on i.id = l.item_id
                    where s.company_id = p_company and s.status = 'posted' and s.date >= a and s.date < b group by i.name order by 3 desc limit 5) x),
    'expenses', (select coalesce(jsonb_agg(x), '[]') from (select ac.name, sum(l.debit - l.credit) amount from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
                   where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b group by ac.name having sum(l.debit - l.credit) > 0 order by 2 desc limit 6) x),
    'pipeline_stages', (select coalesce(jsonb_agg(x), '[]') from (select stage, count(*) n, coalesce(sum(value), 0) amount from public.crm_leads where company_id = p_company and stage not in ('won','lost') group by stage) x),
    'depts', (select coalesce(jsonb_agg(x), '[]') from (select coalesce(d.name, 'بدون قسم') name, count(*) n, count(*) filter (where e.is_saudi) saudi from public.employees e left join public.departments d on d.id = e.department_id
                where e.company_id = p_company and (e.end_date is null or e.end_date >= t) group by 1 order by 2 desc limit 8) x),
    'projects', (select coalesce(jsonb_agg(x), '[]') from (select pr.name, (public.project_progress(pr.id)->>'actual')::numeric actual, (public.project_progress(pr.id)->>'planned')::numeric planned
                   from public.projects pr where pr.company_id = p_company and pr.status = 'active' order by pr.due_date nulls last limit 6) x));
  r := r || jsonb_build_object('x', public.owner_report_x(p_company, a, b), 'd', public.owner_report_d(p_company, a, b, pa));   -- attention items, extra figures, detail tables
  return r || jsonb_build_object('alerts', public.predict_digest(p_company));
end $function$;

CREATE OR REPLACE FUNCTION public.owner_report_d(p_company uuid, p_a date, p_b date, p_pa date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t date := public.riyadh_today(); r jsonb := '{}';
begin
  perform set_config('waad.pr_sys', 'on', true);
  if public.module_on(p_company, 'hr') then
    r := r || jsonb_build_object('hr', jsonb_build_object(
      'leave', (select coalesce(jsonb_agg(x order by x->>'to'), '[]') from (select jsonb_build_object('id', e.id, 'name', e.full_name, 'type', coalesce(lt.name_ar, q.sub), 'type_en', coalesce(lt.name_en, q.sub), 'from', q.from_date, 'to', q.to_date, 'days', q.days) x
                 from public.requests q join public.employees e on e.id = q.employee_id left join public.leave_types lt on lt.code = q.sub
                where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.to_date >= t and q.from_date <= t + 14 order by q.to_date limit 10) z),
      'joined', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'job', e.job_title, 'date', e.hire_date) order by e.hire_date), '[]') from public.employees e where e.company_id = p_company and e.hire_date >= p_a and e.hire_date < p_b),
      'left', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'job', e.job_title, 'date', e.end_date, 'reason', e.end_reason) order by e.end_date), '[]') from public.employees e where e.company_id = p_company and e.end_date >= p_a and e.end_date < p_b),
      'docs', (select coalesce(jsonb_agg(x order by x->>'expiry'), '[]') from (select jsonb_build_object('id', e.id, 'name', e.full_name, 'type', d.doc_type, 'expiry', d.expiry_date, 'days', d.expiry_date - t) x
                from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.expiry_date <= t + 60 order by d.expiry_date limit 12) z),
      'pending', (select coalesce(jsonb_agg(x order by x->>'at'), '[]') from (select jsonb_build_object('id', e.id, 'name', e.full_name, 'kind', q.kind, 'at', q.created_at::date, 'days', t - q.created_at::date) x
                   from public.requests q join public.employees e on e.id = q.employee_id where q.company_id = p_company and q.status = 'pending' order by q.created_at limit 10) z)));
  end if;
  if public.module_on(p_company, 'finance') or public.module_on(p_company, 'sales') then
    r := r || jsonb_build_object('fin', jsonb_build_object(
      'overdue', (select coalesce(jsonb_agg(x order by (x->>'rem')::numeric desc), '[]') from (select jsonb_build_object('pid', p.id, 'party', p.name, 'no', s.no, 'due', s.due_date, 'days', t - s.due_date, 'rem', s.total - public.paid_on(s.id)) x
                   from public.sales_invoices s join public.parties p on p.id = s.party_id where s.company_id = p_company and s.status = 'posted' and s.due_date < t and s.total - public.paid_on(s.id) > 0.005
                   order by s.total - public.paid_on(s.id) desc limit 10) z),
      'bills_due', (select coalesce(jsonb_agg(x order by x->>'due'), '[]') from (select jsonb_build_object('party', p.name, 'no', coalesce(b.supplier_ref, b.no), 'due', b.due_date, 'rem', b.total - public.paid_on(b.id)) x
                     from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = p_company and b.status = 'posted' and b.due_date <= t + 14 and b.total - public.paid_on(b.id) > 0.005
                     order by b.due_date limit 10) z),
      'expenses', (select coalesce(jsonb_agg(x order by (x->>'cur')::numeric desc), '[]') from (select jsonb_build_object('name', ac.name, 'cur', sum(l.debit - l.credit) filter (where e.date >= p_a and e.date < p_b), 'prev', sum(l.debit - l.credit) filter (where e.date >= p_pa and e.date < p_a)) x
                    from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
                   where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= p_pa and e.date < p_b group by ac.name
                   having coalesce(sum(l.debit - l.credit) filter (where e.date >= p_a and e.date < p_b), 0) <> 0 order by sum(l.debit - l.credit) filter (where e.date >= p_a and e.date < p_b) desc nulls last limit 8) z)));
  end if;
  if public.module_on(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'customers', (select coalesce(jsonb_agg(x order by (x->>'cur')::numeric desc), '[]') from (select jsonb_build_object('pid', p.id, 'name', p.name, 'cur', coalesce(sum(s.total) filter (where s.date >= p_a and s.date < p_b), 0), 'prev', coalesce(sum(s.total) filter (where s.date >= p_pa and s.date < p_a), 0), 'n', count(*) filter (where s.date >= p_a and s.date < p_b)) x
                     from public.sales_invoices s join public.parties p on p.id = s.party_id where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= p_pa and s.date < p_b
                     group by p.id, p.name having coalesce(sum(s.total) filter (where s.date >= p_a and s.date < p_b), 0) > 0 order by sum(s.total) filter (where s.date >= p_a and s.date < p_b) desc nulls last limit 8) z),
      'items', (select coalesce(jsonb_agg(x order by (x->>'amount')::numeric desc), '[]') from (select jsonb_build_object('name', i.name, 'qty', sum(l.qty), 'amount', sum(l.amount)) x from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id join public.items i on i.id = l.item_id
                 where s.company_id = p_company and s.status = 'posted' and s.date >= p_a and s.date < p_b group by i.name order by sum(l.amount) desc limit 8) z),
      'reps', (select coalesce(jsonb_agg(x order by (x->>'amount')::numeric desc), '[]') from (select jsonb_build_object('name', e.full_name, 'amount', sum(s.subtotal), 'n', count(*)) x from public.sales_invoices s join public.employees e on e.id = s.sales_rep_id
                where s.company_id = p_company and s.status = 'posted' and s.date >= p_a and s.date < p_b group by e.full_name order by sum(s.subtotal) desc limit 8) z),
      'quotes', (select coalesce(jsonb_agg(x order by x->>'until'), '[]') from (select jsonb_build_object('pid', p.id, 'party', p.name, 'no', o.no, 'until', o.valid_until, 'total', o.total) x from public.sales_orders o join public.parties p on p.id = o.party_id
                  where o.company_id = p_company and o.kind = 'quote' and o.status = 'open' and o.valid_until between t and t + 14 order by o.valid_until limit 8) z)));
  end if;
  if public.module_on(p_company, 'purch') then
    r := r || jsonb_build_object('purch', jsonb_build_object(
      'po', (select coalesce(jsonb_agg(x order by x->>'expected' nulls last), '[]') from (select jsonb_build_object('no', o.no, 'party', p.name, 'date', o.date, 'expected', o.expected_date, 'total', o.total, 'late', o.expected_date < t) x
              from public.purchase_orders o join public.parties p on p.id = o.party_id where o.company_id = p_company and o.status = 'open' order by o.expected_date nulls last limit 10) z),
      'suppliers', (select coalesce(jsonb_agg(x order by (x->>'cur')::numeric desc), '[]') from (select jsonb_build_object('name', p.name, 'cur', coalesce(sum(b.total) filter (where b.date >= p_a and b.date < p_b), 0), 'prev', coalesce(sum(b.total) filter (where b.date >= p_pa and b.date < p_a), 0)) x
                     from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = p_company and b.status = 'posted' and b.date >= p_pa and b.date < p_b
                     group by p.name having coalesce(sum(b.total) filter (where b.date >= p_a and b.date < p_b), 0) > 0 order by sum(b.total) filter (where b.date >= p_a and b.date < p_b) desc nulls last limit 8) z)));
  end if;
  if public.module_on(p_company, 'stock') then
    r := r || jsonb_build_object('stock', jsonb_build_object(
      'running', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'qty', x.on_hand, 'per_day', x.per_day, 'days', x.days_left, 'unit', x.unit) order by x.days_left), '[]') from (select * from public.pr_stock(p_company) z where z.days_left is not null and z.days_left <= 30 order by z.days_left limit 10) x),
      'slow', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'qty', x.on_hand, 'value', x.value, 'last', x.last_sale) order by x.value desc), '[]') from (select * from public.pr_stock(p_company) z where z.slow order by z.value desc limit 8) x),
      'expiring', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'batch', x.batch, 'expiry', x.expiry, 'qty', x.qty, 'unsold', x.unsold) order by x.expiry), '[]') from (select * from public.pr_expiry(p_company) limit 8) x)));
  end if;
  if public.module_on(p_company, 'proj') then
    r := r || jsonb_build_object('proj', jsonb_build_object(
      'list', (select coalesce(jsonb_agg(jsonb_build_object('id', x.project_id, 'name', x.name, 'actual', x.actual, 'due', x.due_date, 'finish', x.finish, 'late', x.late_days, 'eac', x.eac, 'budget', x.budget, 'over', x.over_pct) order by x.due_date nulls last), '[]') from public.pr_projects(p_company) x)));
  end if;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.owner_report_x(p_company uuid, p_a date, p_b date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t date := public.riyadh_today(); co public.companies; r jsonb := '{}'; live int;
begin
  perform set_config('waad.pr_sys', 'on', true);
  select * into co from public.companies where id = p_company;
  select count(*) into live from public.employees where company_id = p_company and (end_date is null or end_date >= t);
  if public.module_on(p_company, 'hr') then
    r := r || jsonb_build_object('hr', jsonb_build_object(
      -- not showing up: attendance on, not exempt, no punch in the last 5 days, not on leave / remote / abroad
      'absent', case when co.att_enabled then (select coalesce(jsonb_agg(e.full_name order by e.full_name), '[]') from public.employees e
                  where e.company_id = p_company and (e.end_date is null or e.end_date >= t) and not e.att_exempt and e.hire_date <= t - 5
                    and not exists(select 1 from public.attendance a where a.employee_id = e.id and a.day > t - 5)
                    and not exists(select 1 from public.requests q where q.employee_id = e.id and q.status = 'approved' and q.kind in ('leave','remote') and q.from_date <= t and q.to_date >= t - 4)
                    and not exists(select 1 from public.exit_visas v where v.employee_id = e.id and v.status = 'issued' and v.returned_on is null and v.travel_on <= t)) end,
      'iqama_60', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.doc_type in ('iqama','work_permit') and d.expiry_date <= t + 60),
      'passport_60', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.doc_type = 'passport' and d.expiry_date <= t + 60),
      'id_60', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.doc_type in ('national_id','health','driving') and d.expiry_date <= t + 60),
      'contracts_60', (select count(*) from public.contracts c join public.employees e on e.id = c.employee_id where c.company_id = p_company and c.status = 'active' and e.end_date is null and c.end_date between t and t + 60),
      'on_leave', (select coalesce(jsonb_agg(distinct e.full_name), '[]') from public.requests q join public.employees e on e.id = q.employee_id where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and t between q.from_date and q.to_date),
      'back_7', (select count(*) from public.requests q where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.to_date between t and t + 7),
      'late_return', (select count(*) from public.exit_visas v where v.company_id = p_company and v.status = 'issued' and v.returned_on is null and v.return_on < t),
      'pending_by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}') from (select kind, count(*) n from public.requests where company_id = p_company and status = 'pending' group by kind) q),
      'penalties_open', (select count(*) from public.penalties where company_id = p_company and status = 'open'),
      'courses_late', (select count(*) from public.course_assignments ca where ca.company_id = p_company and ca.due_on < t and not exists(select 1 from public.course_attempts x where x.course_id = ca.course_id and x.employee_id = ca.employee_id and x.passed)),
      'payroll', (select jsonb_build_object('month', pr.year || '-' || lpad(pr.month::text, 2, '0'), 'status', pr.status, 'n', count(pl.*), 'gross', sum(pl.gross), 'net', sum(pl.net), 'gosi', sum(pl.employer_gosi))
                   from public.payroll_runs pr join public.payroll_lines pl on pl.run_id = pr.id where pr.company_id = p_company and pr.id = (select id from public.payroll_runs where company_id = p_company order by year desc, month desc limit 1)
                   group by pr.year, pr.month, pr.status),
      'turnover_12m', case when live > 0 then round(100.0 * (select count(*) from public.employees where company_id = p_company and end_date between t - 365 and t) / live, 1) end,
      'candidates', (select count(*) from public.candidates c join public.job_openings o on o.id = c.opening_id where c.company_id = p_company and o.status = 'open' and c.stage not in ('hired','rejected'))));
  end if;
  if public.module_on(p_company, 'finance') then
    r := r || jsonb_build_object('fin', jsonb_build_object(
      'bills_overdue', (select jsonb_build_object('n', count(*), 'amount', coalesce(sum(x.total - public.paid_on(x.id)), 0)) from public.purchase_bills x where x.company_id = p_company and x.status = 'posted' and x.due_date < t and x.total - public.paid_on(x.id) > 0.005),
      'cheques_7', (select count(*) from public.cheques where company_id = p_company and status = 'open' and due_date <= t + 7),
      'bank_open', (select count(*) from public.bank_lines where company_id = p_company and status = 'open'),
      'drafts', (select count(*) from public.journal_drafts where company_id = p_company and status = 'pending'),
      'loans_15', (select count(*) from public.facility_instalments where company_id = p_company and paid_on is null and due <= t + 15),
      'vat', (select jsonb_build_object('due_by', y->'vat'->>'due_by', 'expected', y->'vat'->>'expected') from (select public.pr_year_end(p_company) y) q),
      'cash_accounts', (select coalesce(jsonb_agg(jsonb_build_object('name', a.name, 'balance', b.bal) order by b.bal desc), '[]') from public.accounts a
                         join lateral (select coalesce(sum(l.debit - l.credit), 0) bal from public.jl_rows(p_company) l where l.company_id = p_company and l.account_code = a.code) b on true
                        where a.company_id = p_company and not a.is_header and (a.code in ('1110','1120') or a.parent_code in ('1110','1120')) and b.bal <> 0)));
  end if;
  if public.module_on(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'quotes_7', (select jsonb_build_object('n', count(*), 'amount', coalesce(sum(total), 0)) from public.sales_orders where company_id = p_company and kind = 'quote' and status = 'open' and valid_until between t and t + 7),
      'quotes_open', (select coalesce(sum(total), 0) from public.sales_orders where company_id = p_company and kind = 'quote' and status = 'open' and valid_until >= t),
      'tickets', (select count(*) from public.service_tickets where company_id = p_company and status in ('new','open','waiting')),
      'contracts_due', (select count(*) from public.agreements g where g.company_id = p_company and g.direction = 'sale' and g.status = 'active' and g.end_date is not null and g.end_date <= t + greatest(g.notice_days, 7)),
      'returns', (select coalesce(sum(n.total), 0) from public.credit_notes n where n.company_id = p_company and n.kind = 'sales' and n.date >= p_a and n.date < p_b),
      'pos', (select coalesce(sum(s.total), 0) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.pos_shift_id is not null and s.date >= p_a and s.date < p_b)));
  end if;
  if public.module_on(p_company, 'purch') then
    r := r || jsonb_build_object('purch', jsonb_build_object(
      'po_open', (select jsonb_build_object('n', count(*), 'amount', coalesce(sum(total), 0)) from public.purchase_orders where company_id = p_company and status = 'open'),
      'requests', (select count(*) from public.requests where company_id = p_company and kind = 'purchase' and status = 'pending'),
      'top_suppliers', (select coalesce(jsonb_agg(x), '[]') from (select p.name, sum(x.total) amount from public.purchase_bills x join public.parties p on p.id = x.party_id
                         where x.company_id = p_company and x.status = 'posted' and x.date >= p_a and x.date < p_b group by p.name order by 2 desc limit 5) x),
      'suppliers_late', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'pct', s.late_pct)), '[]') from (select * from public.pr_suppliers(p_company) z where z.late_pct >= 30 limit 5) s)));
  end if;
  if public.module_on(p_company, 'stock') then
    r := r || jsonb_build_object('stock', jsonb_build_object(
      'expiring', (select count(*) from public.pr_expiry(p_company)),
      'counts_open', (select count(*) from public.stock_counts where company_id = p_company and status = 'draft'),
      'by_wh', (select coalesce(jsonb_agg(jsonb_build_object('name', w.name, 'value', v.val) order by v.val desc), '[]') from public.warehouses w
                 join lateral (select coalesce(sum(m.qty * coalesce((public.stock_state(m.item_id)).avg_cost, 0)), 0) val from public.stock_moves m where m.warehouse_id = w.id) v on true
                where w.company_id = p_company and v.val > 0)));
  end if;
  if public.module_on(p_company, 'proj') then
    r := r || jsonb_build_object('proj', jsonb_build_object(
      'late', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'days', x.late_days)), '[]') from public.pr_projects(p_company) x where coalesce(x.late_days, 0) > 0),
      'over', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'pct', x.over_pct)), '[]') from public.pr_projects(p_company) x where coalesce(x.over_pct, 0) > 0),
      'timesheets', (select count(*) from public.timesheets where company_id = p_company and status = 'submitted'),
      'milestones_7', (select count(*) from public.project_milestones m join public.projects p on p.id = m.project_id where p.company_id = p_company and p.status = 'active' and m.end_date between t and t + 7 and coalesce(m.progress, 0) < 100),
      'overload', public.pr_overload_n(p_company)));
  end if;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.period_stats(p_company uuid, p_a date, p_b date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with w as (select p_a a, p_b b, public.riyadh_today() t)
  select jsonb_build_object(
    'from', (select a from w), 'to', (select b - 1 from w),
    'sales_n', (select count(*) from public.sales_invoices s, w where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w.a and s.date < w.b),
    'sales', (select coalesce(sum(s.total), 0) from public.sales_invoices s, w where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w.a and s.date < w.b),
    'collected', (select coalesce(sum(p.amount), 0) from public.payments p, w where public.rb_ok(p.branch_id) and p.company_id = p_company and p.direction = 'in' and p.date >= w.a and p.date < w.b),
    'paid_out', (select coalesce(sum(p.amount), 0) from public.payments p, w where public.rb_ok(p.branch_id) and p.company_id = p_company and p.direction = 'out' and p.date >= w.a and p.date < w.b),
    'cash', (select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l where l.company_id = p_company and (l.account_code like '111%' or l.account_code like '112%')),
    'overdue_n', (select count(*) from public.sales_invoices s, w where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and s.due_date < w.t and s.total - public.paid_on(s.id) > 0.005),
    'overdue', (select coalesce(sum(s.total - public.paid_on(s.id)), 0) from public.sales_invoices s, w where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and s.due_date < w.t and s.total - public.paid_on(s.id) > 0.005),
    'late', (select count(*) from public.attendance a, w where public.rd_ok(a.employee_id) and a.company_id = p_company and a.day >= w.a and a.day < w.b and a.late_min > 0),
    'present_days', (select count(*) from public.attendance a, w where public.rd_ok(a.employee_id) and a.company_id = p_company and a.day >= w.a and a.day < w.b and a.check_in is not null),
    'on_leave', (select count(distinct q.employee_id) from public.requests q, w where public.rd_ok(q.employee_id) and q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.from_date < w.b and q.to_date >= w.a),
    'joined', (select count(*) from public.employees e, w where public.rd_ok(e.id) and e.company_id = p_company and e.hire_date >= w.a and e.hire_date < w.b),
    'left', (select count(*) from public.employees e, w where public.rd_ok(e.id) and e.company_id = p_company and e.end_date >= w.a and e.end_date < w.b),
    'pending', (select count(*) from public.requests q where public.rd_ok(q.employee_id) and q.company_id = p_company and q.status = 'pending'),
    'contracts_due', (select count(*) from public.agreements g, w where g.company_id = p_company and g.status = 'active' and g.end_date is not null and g.end_date <= w.t + greatest(g.notice_days, 7)),
    'expiring', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id, w
                 where e.company_id = p_company and e.end_date is null and d.expiry_date between w.t and w.t + 30)
  )
$function$;

CREATE OR REPLACE FUNCTION public.pr_accuracy(p_company uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d date := public.riyadh_today(); months date[]; rev numeric[]; prof numeric[]; first_m date; k int;
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- 18 complete months, starting no earlier than the company's first entry (months before it would be zeros, not history)
  first_m := (select date_trunc('month', min(e.date))::date from public.journal_entries e where e.company_id = p_company and e.source <> 'closing');
  months := array(select g::date from generate_series(greatest(date_trunc('month', d) - interval '18 months', coalesce(first_m, date_trunc('month', d))), date_trunc('month', d) - interval '1 month', interval '1 month') g order by g);
  rev := array(select coalesce((select sum(l.credit - l.debit) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type = 'rev' and e.source <> 'closing' and e.date >= m and e.date < m + interval '1 month'), 0) from unnest(months) m);
  prof := array(select coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end * case when a.type = 'rev' then 1 else -1 end)
                   from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= m and e.date < m + interval '1 month'), 0) from unnest(months) m);
  k := coalesce(array_length(months, 1), 0);
  return jsonb_build_object(
    'months', to_jsonb(array(select to_char(m, 'YYYY-MM') from unnest(months) m)),
    'sales', public.pr_backtest(rev, 6, false), 'profit', public.pr_backtest(prof, 6, true),
    'collections', coalesce((
      with inv as (select i.id, i.no, i.party_id, i.due_date, i.total - public.paid_on(i.id) rem,
                          (select max(p.date) from public.payments p where p.invoice_id = i.id) last_pay
                     from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date > d - 910 and (p_company IN (SELECT public.unscoped_cos()) OR public.branch_ok(p_company, i.branch_id))),
           paid as (select * from inv where rem <= 0.009 and last_pay is not null)
      select jsonb_agg(jsonb_build_object('no', x.no, 'due', x.due_date, 'actual', x.last_pay, 'predicted', x.due_date + x.late, 'err', x.last_pay - (x.due_date + x.late)) order by x.last_pay)
        from (select p.no, p.due_date, p.last_pay,
                     coalesce(round((select avg(greatest(q.last_pay - q.due_date, 0)) from paid q where q.party_id = p.party_id and q.id <> p.id and q.last_pay < p.due_date))::int, 0) late
                from paid p where p.last_pay > d - 180) x), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.pr_expense_outliers(p_company uuid, p_days integer)
 RETURNS TABLE(date date, account_code text, account text, amount numeric, usual numeric, times numeric, memo text, entry_id uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with ln as (select l.account_code, e.date, l.debit amt, coalesce(l.memo, e.memo) memo, e.id eid from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
                join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
               where l.company_id = p_company and a.type = 'exp' and l.debit > 0 and e.source not in ('closing','reversal','payroll','depreciation') and e.date > d - 400),
       st as (select account_code, avg(amt) mu, stddev_samp(amt) sd, count(*) n from ln where date <= d - coalesce(p_days, 30) group by account_code)
  select ln.date, ln.account_code, a.name, ln.amt, round(st.mu, 2), round(ln.amt / nullif(st.mu, 0), 1), ln.memo, ln.eid
    from ln join st on st.account_code = ln.account_code join public.accounts a on a.company_id = p_company and a.code = ln.account_code
   where ln.date > d - coalesce(p_days, 30) and st.n >= 8 and ln.amt > st.mu + 3 * coalesce(st.sd, 0) and ln.amt > st.mu * 2
   order by ln.amt / nullif(st.mu, 0) desc limit 50;
end $function$;

CREATE OR REPLACE FUNCTION public.pr_profit_base(p_company uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d date := public.riyadh_today();
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select jsonb_build_object('months', coalesce(jsonb_agg(jsonb_build_object('month', to_char(g, 'YYYY-MM'), 'rev', round(m.rev, 2), 'cogs', round(m.cogs, 2), 'opex', round(m.opex, 2)) order by g), '[]'))
    from generate_series(date_trunc('month', d) - interval '12 months', date_trunc('month', d) - interval '1 month', interval '1 month') g
    cross join lateral (select coalesce(sum(case when a.type = 'rev' then l.credit - l.debit end), 0) rev,
                               coalesce(sum(case when a.type = 'exp' and a.code = '5100' then l.debit - l.credit end), 0) cogs,
                               coalesce(sum(case when a.type = 'exp' and a.code <> '5100' then l.debit - l.credit end), 0) opex
                          from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                         where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= g and e.date < g + interval '1 month') m);
end $function$;

CREATE OR REPLACE FUNCTION public.pr_year_end(p_company uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d date := public.riyadh_today(); y int := extract(year from d)::int; m int := extract(month from d)::int; hist numeric[]; ytd numeric; fc numeric[]; q0 date; qe date; vo numeric; vi numeric; frac numeric;
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  hist := array(select coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end * case when a.type = 'rev' then 1 else -1 end)
                   from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= g and e.date < g + interval '1 month'), 0)
                from generate_series(date_trunc('month', d) - interval '12 months', date_trunc('month', d) - interval '1 month', interval '1 month') g order by g);
  ytd := coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end * case when a.type = 'rev' then 1 else -1 end)
                   from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= make_date(y, 1, 1) and e.date <= d), 0);
  fc := public.forecast_trend(hist, 12 - m + 1);
  frac := (d - date_trunc('month', d)::date + 1)::numeric / extract(day from (date_trunc('month', d) + interval '1 month - 1 day'));
  q0 := date_trunc('quarter', d)::date; qe := (q0 + interval '3 months - 1 day')::date;
  select coalesce(sum(credit - debit), 0) into vo from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = '2200' and e.date between q0 and d;
  select coalesce(sum(debit - credit), 0) into vi from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = '1400' and e.date between q0 and d;
  return jsonb_build_object('ytd', round(ytd, 2), 'rest', round(coalesce((select sum(x) from unnest(fc) x), 0) - coalesce(fc[1], 0) * frac, 2),
    'year_end', round(ytd + coalesce((select sum(x) from unnest(fc) x), 0) - coalesce(fc[1], 0) * frac, 2), 'history', to_jsonb(hist),
    'vat', jsonb_build_object('from', q0, 'to', qe, 'due_by', (qe + interval '1 month')::date, 'output', round(vo, 2), 'input', round(vi, 2), 'so_far', round(vo - vi, 2),
       'expected', round((vo - vi) / greatest((d - q0 + 1)::numeric / (qe - q0 + 1), 0.05), 2)));
end $function$;

CREATE OR REPLACE FUNCTION public.project_pnl(p_company uuid)
 RETURNS TABLE(project_id uuid, contract numeric, invoiced numeric, collected numeric, revenue numeric, cost numeric, cost_budget numeric, unposted_labor numeric, hours numeric, progress jsonb, eac numeric, margin numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.module_on(p_company, 'proj') then raise exception 'هذا القسم غير مشمول في باقة منشأتك' using errcode = '42501'; end if;
  if not (public.proj_can(p_company) or exists(select 1 from public.projects x where x.company_id = p_company and x.manager_id = public.my_employee(p_company))) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with b as (
    select p.id, p.cost_center_id cc, p.billing, p.contract_value, p.cost_budget, public.project_progress(p.id) pg from public.projects p where p.company_id = p_company and (public.proj_can(p_company) or p.manager_id = public.my_employee(p_company))),
  g as (
    select b.id, coalesce(sum(l.credit - l.debit) filter (where a.type = 'rev'), 0) rv, coalesce(sum(l.debit - l.credit) filter (where a.type = 'exp'), 0) ex
      from b left join public.jl_rows(p_company) l on l.company_id = p_company and l.cost_center_id = b.cc
      left join public.accounts a on a.company_id = l.company_id and a.code = l.account_code group by b.id),
  s as (
    select b.id, coalesce(sum(i.subtotal), 0) inv, coalesce(sum(least(public.paid_on(i.id), i.total)), 0) col
      from b left join public.sales_invoices i on i.company_id = p_company and i.cost_center_id = b.cc and i.status = 'posted' group by b.id),
  h as (
    select b.id, coalesce(sum(t.hours), 0) hrs,
           coalesce(sum(t.hours * public.emp_hour_cost(t.employee_id, t.work_date)) filter (where t.status = 'approved' and t.cost_entry is null), 0) un
      from b left join public.timesheets t on t.project_id = b.id group by b.id)
  select b.id, case when b.billing = 'fixed' then b.contract_value else coalesce(b.contract_value, s.inv) end, s.inv, s.col, g.rv,
         round(g.ex, 2), b.cost_budget, round(h.un, 2), h.hrs, b.pg,
         -- estimate at completion: actual cost ÷ % complete, never below the actual
         case when coalesce((b.pg->>'actual')::numeric, 0) > 0 then round(greatest(g.ex + h.un, (g.ex + h.un) * 100 / (b.pg->>'actual')::numeric), 2) else b.cost_budget end,
         round(case when b.billing = 'fixed' then b.contract_value else coalesce(b.contract_value, s.inv) end
           - case when coalesce((b.pg->>'actual')::numeric, 0) > 0 then greatest(g.ex + h.un, (g.ex + h.un) * 100 / (b.pg->>'actual')::numeric) else coalesce(b.cost_budget, g.ex + h.un) end, 2)
    from b join g on g.id = b.id join s on s.id = b.id join h on h.id = b.id;
end $function$;

CREATE OR REPLACE FUNCTION public.scenario_compare(p_company uuid, p_year integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not (public.fin_can(p_company, 'reports') or public.fin_can(p_company, 'coa')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'scenarios', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by created_at) from public.budget_scenarios where company_id = p_company and year = p_year), '[]'),
    'rows', coalesce((select jsonb_agg(x order by x->>'code') from (
      select jsonb_build_object('code', a.code, 'name', a.name, 'type', a.type,
        'budget', coalesce((select sum(m) from public.budgets b, unnest(b.months) m where b.company_id = p_company and b.year = p_year and b.account_code = a.code), 0),
        'actual', coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
                   where l.company_id = p_company and l.account_code = a.code and extract(year from e.date) = p_year and e.source <> 'closing'), 0),
        'sc', coalesce((select jsonb_object_agg(sl.scenario_id, (select sum(m) from unnest(sl.months) m)) from public.budget_scenario_lines sl join public.budget_scenarios s on s.id = sl.scenario_id
                   where s.company_id = p_company and s.year = p_year and sl.account_code = a.code), '{}')) x
        from public.accounts a where a.company_id = p_company and a.type in ('rev','exp') and not a.is_header
         and (exists(select 1 from public.budgets b where b.company_id = p_company and b.year = p_year and b.account_code = a.code)
           or exists(select 1 from public.budget_scenario_lines sl join public.budget_scenarios s on s.id = sl.scenario_id where s.company_id = p_company and s.year = p_year and sl.account_code = a.code))) q), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.scenario_create(p_company uuid, p_year integer, p_name text, p_from text, p_pct numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v uuid; f numeric := 1 + coalesce(p_pct, 0) / 100;
begin
  perform public.require_fin(p_company, 'coa');
  if p_from not in ('budget','actual','empty') then raise exception 'المصدر غير صحيح' using errcode = '22023'; end if;
  if coalesce(p_pct, 0) < -100 or coalesce(p_pct, 0) > 1000 then raise exception 'النسبة غير منطقية' using errcode = '22023'; end if;
  insert into public.budget_scenarios(company_id, year, name) values (p_company, p_year, btrim(p_name)) returning id into v;
  if p_from = 'budget' then
    insert into public.budget_scenario_lines(scenario_id, company_id, account_code, months)
      select v, p_company, b.account_code, array(select round(sum(b2.months[i]) * f, 2) from generate_series(1, 12) i, public.budgets b2 where b2.company_id = p_company and b2.year = p_year and b2.account_code = b.account_code group by i order by i)
        from public.budgets b where b.company_id = p_company and b.year = p_year group by b.account_code;
  elsif p_from = 'actual' then
    insert into public.budget_scenario_lines(scenario_id, company_id, account_code, months)
      select v, p_company, a.code, array(select round(coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
                where l.company_id = p_company and l.account_code = a.code and e.date >= make_date(p_year - 1, i, 1) and e.date < (make_date(p_year - 1, i, 1) + interval '1 month') and e.source <> 'closing'), 0) * f, 2) from generate_series(1, 12) i order by i)
        from public.accounts a where a.company_id = p_company and a.type in ('rev','exp') and not a.is_header
         and exists(select 1 from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = a.code and extract(year from e.date) = p_year - 1);
  end if;
  return v;
end $function$;

CREATE OR REPLACE FUNCTION public.weekly_report(p_company uuid, p_from date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with w as (select p_from a, p_from + 7 b, public.riyadh_today() t)
  select jsonb_build_object(
    'from', (select a from w), 'to', (select b - 1 from w),
    'sales_n', (select count(*) from public.sales_invoices s, w where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w.a and s.date < w.b),
    'sales', (select coalesce(sum(s.total), 0) from public.sales_invoices s, w where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w.a and s.date < w.b),
    'collected', (select coalesce(sum(p.amount), 0) from public.payments p, w where p.company_id = p_company and p.direction = 'in' and p.date >= w.a and p.date < w.b),
    'paid_out', (select coalesce(sum(p.amount), 0) from public.payments p, w where p.company_id = p_company and p.direction = 'out' and p.date >= w.a and p.date < w.b),
    'cash', (select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l where l.company_id = p_company and (l.account_code like '111%' or l.account_code like '112%')),
    'overdue_n', (select count(*) from public.sales_invoices s, w where s.company_id = p_company and s.status = 'posted' and s.due_date < w.t and s.total - public.paid_on(s.id) > 0.005),
    'overdue', (select coalesce(sum(s.total - public.paid_on(s.id)), 0) from public.sales_invoices s, w where s.company_id = p_company and s.status = 'posted' and s.due_date < w.t and s.total - public.paid_on(s.id) > 0.005),
    'late', (select count(*) from public.attendance a, w where a.company_id = p_company and a.day >= w.a and a.day < w.b and a.late_min > 0),
    'present_days', (select count(*) from public.attendance a, w where a.company_id = p_company and a.day >= w.a and a.day < w.b and a.check_in is not null),
    'on_leave', (select count(distinct q.employee_id) from public.requests q, w where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.from_date < w.b and q.to_date >= w.a),
    'joined', (select count(*) from public.employees e, w where e.company_id = p_company and e.hire_date >= w.a and e.hire_date < w.b),
    'left', (select count(*) from public.employees e, w where e.company_id = p_company and e.end_date >= w.a and e.end_date < w.b),
    'pending', (select count(*) from public.requests q where q.company_id = p_company and q.status = 'pending'),
    'contracts_due', (select count(*) from public.agreements g, w where g.company_id = p_company and g.status = 'active' and g.end_date is not null and g.end_date <= w.t + greatest(g.notice_days, 7)),
    'expiring', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id, w
                 where e.company_id = p_company and e.end_date is null and d.expiry_date between w.t and w.t + 30)
  )
$function$;

CREATE OR REPLACE FUNCTION public.pr_cashflow(p_company uuid, p_weeks integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d date := public.riyadh_today(); k int := least(greatest(coalesce(p_weeks, 13), 4), 26); exps jsonb; bal numeric; pay numeric; payday int; other numeric; w jsonb := '[]'; i int;
        ws date; we date; cin numeric; cout numeric; low int; vat_due numeric; ren jsonb; sc uuid[];
        p_ar numeric; p_rec numeric; vf numeric; p_bills numeric; p_loans numeric; p_pay numeric; p_vat numeric; p_ren numeric; bills jsonb;
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.pr_scope(p_company);
  -- recurring invoices carry VAT only for a VAT-registered company (the same rule as the project claims, 0263)
  select case when nullif(btrim(coalesce(vat_no, '')), '') is null then 1 else 1.15 end into vf from public.companies where id = p_company;
  bal := coalesce((select sum(l.debit - l.credit) from public.jl_rows(p_company) l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                     where l.company_id = p_company and (a.code in ('1110','1120') or a.parent_code in ('1110','1120'))), 0);
  select coalesce(sum(pl.net), 0), coalesce(max(extract(day from r.pay_date))::int, 27) into pay, payday from public.payroll_lines pl join public.payroll_runs r on r.id = pl.run_id join public.employees pe on pe.id = pl.employee_id
   where (sc is null or coalesce(pe.branch_id = any(sc), false)) and r.company_id = p_company and r.id = (select id from public.payroll_runs where company_id = p_company and status in ('approved','paid') order by year desc, month desc limit 1);
  if pay = 0 then pay := coalesce((select sum(basic + housing + transport) from public.employees where company_id = p_company and (end_date is null or end_date >= d) and (sc is null or coalesce(branch_id = any(sc), false))), 0); end if;
  other := coalesce((select sum(amount) from public.payments where company_id = p_company and direction = 'out' and bill_id is null and date > d - 90 and (sc is null or coalesce(branch_id = any(sc), false))), 0) / 13.0;
  vat_due := greatest(coalesce((select sum(credit - debit) from public.jl_rows(p_company) where company_id = p_company and account_code = '2200'), 0)
                    - coalesce((select sum(debit - credit) from public.jl_rows(p_company) where company_id = p_company and account_code = '1400'), 0), 0);
  ren := case when sc is null then public.expat_renewals_raw(p_company)->'by_month' else '[]'::jsonb end;
  -- each expected collection keeps its customer (name, risk) so a recommendation can name who to call
  select coalesce(jsonb_agg(x || jsonb_build_object('name', c.name, 'risk', c.risk, 'late', c.avg_late)), '[]') into exps
    from public.pr_customers_pay(p_company) c, jsonb_array_elements(c.expected) x;
  for i in 0..k - 1 loop
    ws := d + i * 7; we := ws + 6;
    p_ar := coalesce((select sum((x->>'rem')::numeric) from jsonb_array_elements(exps) x where greatest((x->>'expected')::date, d) between ws and we), 0);
    p_rec := coalesce((select sum((select sum((l->>'qty')::numeric * (l->>'price')::numeric) from jsonb_array_elements(r.lines) l) * coalesce(vf, 1.15)) from public.recurring_invoices r
                      where sc is null and r.company_id = p_company and r.active and r.next_date between ws and we), 0);
    p_bills := coalesce((select sum(b.total - public.paid_on(b.id)) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.total - public.paid_on(b.id) > 0.009 and (sc is null or coalesce(b.branch_id = any(sc), false))
                       and greatest(b.due_date, d) between ws and we), 0);
    p_loans := coalesce((select sum(principal + profit) from public.facility_instalments where sc is null and company_id = p_company and paid_on is null and greatest(due, d) between ws and we), 0);
    p_pay := case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g)::int = least(payday, extract(day from (date_trunc('month', g) + interval '1 month - 1 day'))::int)) then pay else 0 end;
    p_vat := case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g) = 28 and extract(month from g)::int % 3 = 1) then vat_due else 0 end;
    p_ren := coalesce((select sum((x->>'amount')::numeric) from jsonb_array_elements(ren) x where (x->>'month')::date between ws and we
                       or ((x->>'month')::date < d and i = 0)), 0);
    cin := p_ar + p_rec;
    cout := p_bills + p_loans + p_pay + p_vat + p_ren + other;
    bal := bal + cin - cout;
    w := w || jsonb_build_object('week', ws, 'in', round(cin, 2), 'out', round(cout, 2), 'balance', round(bal, 2), 'low', bal < pay,
      'parts', jsonb_build_object('ar', round(p_ar, 2), 'rec', round(p_rec, 2), 'bills', round(p_bills, 2), 'loans', round(p_loans, 2), 'pay', round(p_pay, 2),
                                  'vat', round(p_vat, 2), 'ren', round(p_ren, 2), 'other', round(other, 2)));
  end loop;
  select min((x->>'i')::int) into low from (select jsonb_build_object('i', n, 'b', e) x from jsonb_array_elements(w) with ordinality t(e, n) where (e->>'low')::boolean) q;
  -- the supplier bills that fall in the period (for «ask to defer» recommendations and the «delay payments» scenario)
  select coalesce(jsonb_agg(jsonb_build_object('no', b.no, 'name', p.name, 'due', greatest(b.due_date, d), 'rem', round(b.total - public.paid_on(b.id), 2)) order by greatest(b.due_date, d)), '[]') into bills
    from public.purchase_bills b join public.parties p on p.id = b.party_id
   where b.company_id = p_company and b.status = 'posted' and b.total - public.paid_on(b.id) > 0.009 and greatest(b.due_date, d) <= d + k * 7 - 1
     and (sc is null or coalesce(b.branch_id = any(sc), false));
  return jsonb_build_object('weeks', w, 'payroll', round(pay, 2), 'other_weekly', round(other, 2), 'vat_due', round(vat_due, 2), 'first_low_week', low,
    'opening', round(coalesce((select sum(l.debit - l.credit) from public.jl_rows(p_company) l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                     where l.company_id = p_company and (a.code in ('1110','1120') or a.parent_code in ('1110','1120'))), 0), 2),
    'collections', (select coalesce(jsonb_agg(jsonb_build_object('no', x->>'no', 'name', x->>'name', 'risk', (x->>'risk')::int, 'rem', (x->>'rem')::numeric,
                       'expected', greatest((x->>'expected')::date, d), 'due', (x->>'due')::date) order by greatest((x->>'expected')::date, d)), '[]')
                      from jsonb_array_elements(exps) x where greatest((x->>'expected')::date, d) <= d + k * 7 - 1),
    'bills', bills);
end $function$;

CREATE OR REPLACE FUNCTION public.spend_summary(p_company uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare sc uuid[] := public.jl_scope(p_company);
begin
  perform public.require_fin(p_company, 'reports');
  return jsonb_build_object(
    'months', (select coalesce(jsonb_agg(x order by x->>'m'), '[]') from (select jsonb_build_object('m', to_char(e.date, 'YYYY-MM'), 'v', sum(l.debit - l.credit)) x
       from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
      where l.company_id = p_company and a.type = 'exp' and e.date between p_from and p_to group by to_char(e.date, 'YYYY-MM')) t),
    'accounts', (select coalesce(jsonb_agg(x order by (x->>'v')::numeric desc), '[]') from (select jsonb_build_object('k', a.code, 'n', a.name, 'v', sum(l.debit - l.credit)) x
       from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
      where l.company_id = p_company and a.type = 'exp' and e.date between p_from and p_to group by a.code, a.name having sum(l.debit - l.credit) <> 0 order by sum(l.debit - l.credit) desc limit 12) t),
    'ccs', (select coalesce(jsonb_agg(x order by (x->>'v')::numeric desc), '[]') from (select jsonb_build_object('n', coalesce(c.name, '—'), 'v', sum(l.debit - l.credit)) x
       from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
       left join public.cost_centers c on c.id = l.cost_center_id
      where l.company_id = p_company and a.type = 'exp' and e.date between p_from and p_to group by c.name having sum(l.debit - l.credit) <> 0) t),
    'suppliers', (select coalesce(jsonb_agg(x order by (x->>'v')::numeric desc), '[]') from (select jsonb_build_object('n', p.name, 'v', sum(b.total), 'c', count(*)) x
       from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = p_company and b.status = 'posted' and b.date between p_from and p_to and (sc is null or coalesce(b.branch_id = any(sc), false))
      group by p.name order by sum(b.total) desc limit 10) t),
    'claims', (select coalesce(jsonb_agg(x order by (x->>'v')::numeric desc), '[]') from (select jsonb_build_object('n', coalesce(d.name, '—'), 'k', r.kind, 'v', sum(r.amount), 'c', count(*)) x
       from public.requests r join public.employees e on e.id = r.employee_id left join public.departments d on d.id = e.department_id
      where r.company_id = p_company and r.kind in ('expense','trip') and r.status = 'approved' and coalesce(r.from_date, r.created_at::date) between p_from and p_to and (sc is null or coalesce(e.branch_id = any(sc), false))
      group by d.name, r.kind) t),
    'pending', (select coalesce(sum(r.amount), 0) from public.requests r join public.employees e on e.id = r.employee_id where r.company_id = p_company and r.kind in ('expense','trip','advance') and r.status = 'pending'
                 and (sc is null or coalesce(e.branch_id = any(sc), false))));
end $function$;

CREATE OR REPLACE FUNCTION public.sales_forecast(p_company uuid, p_ahead integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare sc uuid[] := public.jl_scope(p_company); m0 date := date_trunc('month', public.riyadh_today())::date; hist numeric[]; k int := least(greatest(coalesce(p_ahead, 3), 1), 12);
begin
  perform public.require_fin(p_company, 'sales');
  hist := array(select coalesce((select sum(s.subtotal) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= g and s.date < g + interval '1 month' and (sc is null or coalesce(s.branch_id = any(sc), false))), 0)
                     - coalesce((select sum(n.subtotal) from public.credit_notes n where n.company_id = p_company and n.kind = 'sales' and n.date >= g and n.date < g + interval '1 month'
                       and (sc is null or coalesce((select i.branch_id from public.sales_invoices i where i.id = n.doc_id) = any(sc), false))), 0)
                  from generate_series(m0 - interval '12 months', m0 - interval '1 month', interval '1 month') g order by g);
  return jsonb_build_object(
    'history', (select jsonb_agg(jsonb_build_object('month', to_char(m0 - make_interval(months => 12 - i + 1), 'YYYY-MM'), 'sales', hist[i])) from generate_series(1, 12) i),
    'this_month', coalesce((select sum(s.subtotal) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= m0 and (sc is null or coalesce(s.branch_id = any(sc), false))), 0),
    'forecast', (select jsonb_agg(jsonb_build_object('month', to_char(m0 + make_interval(months => i - 1), 'YYYY-MM'), 'trend', f[i],
        'pipeline', coalesce((select sum(l.value * coalesce(l.probability, 0) / 100.0) from public.crm_leads l where l.company_id = p_company and l.stage not in ('won','lost')
                        and l.expected_close >= m0 + make_interval(months => i - 1) and l.expected_close < m0 + make_interval(months => i)), 0)))
      from (select public.forecast_linear(hist, k) f) x, generate_series(1, k) i),
    'pipeline_open', coalesce((select sum(value) from public.crm_leads where company_id = p_company and stage not in ('won','lost')), 0),
    'pipeline_late', coalesce((select sum(value) from public.crm_leads where company_id = p_company and stage not in ('won','lost') and expected_close < m0), 0));
end $function$;

CREATE OR REPLACE FUNCTION public.project_milestone_costs(p_project uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare co uuid := (select p.company_id from public.projects p where p.id = p_project);
begin
  perform public.require_proj_of(p_project);
  return coalesce((select jsonb_object_agg(x.milestone_id, x.s) from (select l.milestone_id, sum(l.debit - l.credit) s from public.jl_rows(co) l
     join public.project_milestones m on m.id = l.milestone_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
     where m.project_id = p_project and a.type = 'exp' group by 1) x), '{}');
end $function$;

CREATE OR REPLACE FUNCTION public.books_checks(p_company uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare sc uuid[] := public.jl_scope(p_company); td date := public.riyadh_today(); res jsonb := '[]'; n int; amt numeric; r record;
begin
  if not public.fin_can(p_company, 'reports') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- a cash or bank account below zero is impossible in reality: a receipt or payment is missing or posted to the wrong account
  for r in select a.code, a.name, coalesce(sum(l.debit - l.credit), 0) bal from public.accounts a
             left join public.jl_rows(p_company) l on l.company_id = a.company_id and l.account_code = a.code
            where a.company_id = p_company and a.parent_code = '1100' and not a.is_header group by a.code, a.name having coalesce(sum(l.debit - l.credit), 0) < -0.005 loop
    res := res || jsonb_build_array(jsonb_build_object('k', 'neg_cash', 'code', r.code, 'name', r.name, 'amount', round(r.bal, 2)));
  end loop;
  -- hand-made entries on the VAT accounts in the last three months change the return: worth a second look
  select count(distinct e.id) into n from public.journal_entries e join public.jl_rows(p_company) l on l.entry_id = e.id
   where e.company_id = p_company and e.source = 'manual' and l.account_code in ('1400','2200') and e.date >= (td - interval '3 months')::date;
  if n > 0 then res := res || jsonb_build_array(jsonb_build_object('k', 'vat_manual', 'n', n)); end if;
  select count(*), coalesce(sum(i.total - public.paid_on(i.id)), 0) into n, amt from public.sales_invoices i
   where i.company_id = p_company and i.status = 'posted' and i.due_date < td - 90 and i.total - public.paid_on(i.id) > 0.005 and (sc is null or coalesce(i.branch_id = any(sc), false));
  if n > 0 then res := res || jsonb_build_array(jsonb_build_object('k', 'ar_90', 'n', n, 'amount', round(amt, 2))); end if;
  select count(*), coalesce(sum(b.total - public.paid_on(b.id)), 0) into n, amt from public.purchase_bills b
   where b.company_id = p_company and b.status = 'posted' and b.due_date < td - 90 and b.total - public.paid_on(b.id) > 0.005 and (sc is null or coalesce(b.branch_id = any(sc), false));
  if n > 0 then res := res || jsonb_build_array(jsonb_build_object('k', 'ap_90', 'n', n, 'amount', round(amt, 2))); end if;
  -- books still open two months back while entries exist there
  if exists(select 1 from public.journal_entries e where e.company_id = p_company and e.date < (date_trunc('month', td) - interval '1 month')::date)
     and coalesce((select books_closed_through from public.companies where id = p_company), '1900-01-01') < (date_trunc('month', td) - interval '1 month' - interval '1 day')::date then
    res := res || jsonb_build_array(jsonb_build_object('k', 'open_books', 'through', (select books_closed_through from public.companies where id = p_company),
      'should', (date_trunc('month', td) - interval '1 month' - interval '1 day')::date));
  end if;
  return res;
end $function$;

CREATE OR REPLACE FUNCTION public.reverse_source(p_company uuid, p_source_id uuid, p_date date, p_memo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare j record;
begin
  for j in select * from public.journal_entries where company_id = p_company and source_id = p_source_id and reverses is null
           and not exists(select 1 from public.journal_entries r where r.reverses = journal_entries.id) loop
    perform public.post_journal(p_company, p_date, p_memo || ' — ' || j.no, 'reversal', p_source_id,
      (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'cc', cost_center_id, 'br', branch_id)) from public.journal_lines where entry_id = j.id), j.id);
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.project_eq_unpost()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if old.entry_id is not null then
    if not public.has_role(old.company_id, array['owner','admin','finance']) then raise exception 'تكلفة مرحّلة — يحذفها المالك أو الإدارة أو المالية'; end if;
    perform public.post_journal(old.company_id, public.riyadh_today(), 'عكس تكلفة معدات — ' || old.equipment, 'reversal', old.id,
      (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'cc', cost_center_id, 'br', branch_id)) from public.journal_lines where entry_id = old.entry_id), old.entry_id);
  end if;
  return old;
end $function$;

CREATE OR REPLACE FUNCTION public.vehicle_logs_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'UPDATE' then
    if old.entry_id is not null and (new.amount, new.paid_from, new.day) is distinct from (old.amount, old.paid_from, old.day) then
      raise exception 'المصروف مُرحّل في الحسابات: احذفه وسجّله من جديد'; end if;
    return new;
  end if;
  if old.entry_id is not null then
    if auth.uid() is not null and not public.has_role(old.company_id, array['owner','admin','finance']) then
      raise exception 'حذف مصروف مُرحّل للمالك ومدير النظام والمدير المالي فقط' using errcode = '42501'; end if;
    perform public.post_journal(old.company_id, current_date, 'عكس مصروف سيارة محذوف', 'reversal', null,
      (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'cc', cost_center_id, 'br', branch_id)) from public.journal_lines where entry_id = old.entry_id), old.entry_id);
  end if;
  return old;
end $function$;

CREATE OR REPLACE FUNCTION public.depreciation_undo(p_company uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare last date; eid uuid;
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);
  select max(period) into last from public.asset_depreciation where company_id = p_company;
  if last is null then raise exception 'لا يوجد إهلاك'; end if;
  select entry_id into eid from public.asset_depreciation where company_id = p_company and period = last limit 1;
  if exists(select 1 from public.fixed_assets f join public.asset_depreciation d on d.asset_id = f.id where d.company_id = p_company and d.period = last and f.status = 'disposed') then
    raise exception 'استُبعد أصل بعد هذا الإهلاك — لا يُلغى'; end if;
  perform public.post_journal(p_company, current_date, 'إلغاء إهلاك ' || to_char(last, 'YYYY-MM'), 'reversal', null,
    (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'br', branch_id)) from public.journal_lines where entry_id = eid), eid);
  delete from public.asset_depreciation where company_id = p_company and period = last;
  return to_char(last, 'YYYY-MM');
end $function$;

CREATE OR REPLACE FUNCTION public.opening_undo(p_company uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b public.opening_batches; m record;
begin
  perform public.require_role(p_company, array['owner','admin','finance']);
  select * into b from public.opening_batches where company_id = p_company and status = 'posted' for update;
  if not found then raise exception 'لا توجد أرصدة افتتاحية'; end if;
  if exists(select 1 from public.journal_entries j where j.company_id = p_company and j.source <> 'opening' and not exists(select 1 from public.opening_batches ob where ob.id = j.source_id)) then
    raise exception 'سُجّلت عمليات بعد الأرصدة الافتتاحية — صحّحها بقيد يدوي بدل الإلغاء'; end if;
  perform public.post_journal(p_company, b.date, 'إلغاء الأرصدة الافتتاحية', 'reversal', b.id,
    (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'br', branch_id)) from public.journal_lines where entry_id = b.entry_id), b.entry_id);
  for m in select * from public.stock_moves where source_id = b.id and qty > 0 loop
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
    values (p_company, m.item_id, m.warehouse_id, b.date, -m.qty, -m.value, 'adjust', b.id, 'إلغاء رصيد افتتاحي');
  end loop;
  perform set_config('waad.opening_undo', '1', true);
  update public.sales_invoices set status = 'void' where company_id = p_company and is_opening and status = 'posted';
  update public.purchase_bills set status = 'void' where company_id = p_company and is_opening and status = 'posted';
  perform set_config('waad.opening_undo', '', true);
  update public.opening_batches set status = 'undone' where id = b.id;
end $function$;

CREATE OR REPLACE FUNCTION public.year_reopen(p_company uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f public.fiscal_closings;
begin
  perform public.require_role(p_company, array['owner']);
  if length(trim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب إعادة فتح السنة'; end if;
  select * into f from public.fiscal_closings where company_id = p_company and status = 'closed' order by year_end desc limit 1 for update;
  if not found then raise exception 'لا توجد سنة مقفلة'; end if;
  perform set_config('waad.closing', '1', true);
  perform public.post_journal(p_company, f.year_end, 'إعادة فتح السنة المالية — ' || trim(p_reason), 'reversal', null,
    (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'br', branch_id)) from public.journal_lines where entry_id = f.entry_id), f.entry_id);
  perform set_config('waad.closing', '', true);
  update public.fiscal_closings set status = 'reopened', reason = trim(p_reason) where id = f.id;
end $function$;

CREATE OR REPLACE FUNCTION public.contract_rev_preview(p_company uuid, p_date date, p_est jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb := '[]'; p record; cost numeric; billed numeric; est numeric; pct numeric; rec numeric; loss numeric;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  for p in select pr.id, pr.no, pr.name, pr.cost_center_id cc, pr.contract_value cv, pr.cost_budget cb from public.projects pr
            where pr.company_id = p_company and pr.billing in ('fixed', 'claims') and pr.status <> 'cancelled' and coalesce(pr.contract_value, 0) > 0 and pr.cost_center_id is not null
            order by pr.no loop
    select coalesce(sum(l.debit - l.credit) filter (where a.type = 'exp'), 0), coalesce(sum(l.credit - l.debit) filter (where a.type = 'rev'), 0) into cost, billed
      from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
     where l.company_id = p_company and l.cost_center_id = p.cc and e.date <= p_date and e.source <> 'contract';
    est := coalesce(nullif(p_est->>(p.id::text), '')::numeric, p.cb);
    if est is null or est <= 0 then
      r := r || jsonb_build_object('project', p.id, 'no', p.no, 'name', p.name, 'contract', p.cv, 'cost', round(cost, 2), 'billed', round(billed, 2), 'est', null, 'skip', 'no_estimate');
      continue; end if;
    est := greatest(est, cost);                                   -- the estimate is never below what was already spent
    pct := case when est > 0 then least(1, cost / est) else 0 end;
    rec := round(p.cv * pct, 2);
    loss := case when est > p.cv then round((est - p.cv) * (1 - pct), 2) else 0 end;   -- the rest of an expected loss, provided now
    r := r || jsonb_build_object('project', p.id, 'no', p.no, 'name', p.name, 'contract', p.cv, 'est', round(est, 2), 'cost', round(cost, 2), 'pct', round(pct * 100, 2),
      'recognised', rec, 'billed', round(billed, 2), 'adj', round(rec - billed, 2), 'loss', loss, 'cc', p.cc);
  end loop;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.fx_reval_preview(p_company uuid, p_date date, p_rates jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb := '[]'; x record; rate numeric; rem numeric; fxrem numeric; nw numeric;
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);
  for x in select 'sales' k, i.id, i.no, i.currency, i.total, i.fx_total, i.date, (select name from public.parties where id = i.party_id) party from public.sales_invoices i
             where i.company_id = p_company and i.status = 'posted' and i.currency is not null and i.date <= p_date
           union all
           select 'purchase', b.id, b.no, b.currency, b.total, b.fx_total, b.date, (select name from public.parties where id = b.party_id) from public.purchase_bills b
             where b.company_id = p_company and b.status = 'posted' and b.currency is not null and b.date <= p_date loop
    rem := x.total - public.paid_on(x.id);
    continue when rem <= 0.009 or coalesce(x.fx_total, 0) <= 0;
    rate := coalesce(nullif(p_rates->>x.currency, '')::numeric, (select c.rate from public.currencies c where c.company_id = p_company and c.code = x.currency));
    continue when rate is null or rate <= 0;
    fxrem := round(x.fx_total * rem / x.total, 2); nw := round(fxrem * rate, 2);
    continue when abs(nw - rem) < 0.01;
    r := r || jsonb_build_array(jsonb_build_object('kind', x.k, 'id', x.id, 'no', x.no, 'party', x.party, 'currency', x.currency, 'fx', fxrem, 'carrying', rem, 'rate', rate, 'new', nw,
           'diff', case x.k when 'sales' then nw - rem else rem - nw end));   -- + = gain for the company
  end loop;
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.zakat_inputs(p_company uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare eq numeric; li numeric; de numeric; ta numeric; pb numeric;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  if p_to < p_from then raise exception 'نهاية السنة قبل بدايتها'; end if;
  with b as (select a.code, a.type, sum(l.debit - l.credit) dr from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
             join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
             where l.company_id = p_company and e.date <= p_to group by a.code, a.type)
  select coalesce(-sum(dr) filter (where type in ('equity','rev','exp')), 0),
         coalesce(-sum(dr) filter (where type = 'liab' and (code = '2500' or code >= '2600')), 0),
         coalesce(sum(dr) filter (where code ~ '^17'), 0),
         coalesce(sum(dr) filter (where type = 'asset'), 0)
    into eq, li, de, ta from b;
  select coalesce(sum(l.credit - l.debit), 0) into pb from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
    join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where l.company_id = p_company and e.date between p_from and p_to and a.type in ('rev','exp') and a.code <> '5960' and e.source <> 'closing';
  return jsonb_build_object('equity', round(eq, 2), 'liabilities', round(greatest(li, 0), 2), 'deducted', round(greatest(de, 0), 2), 'assets', round(ta, 2),
    'profit_book', round(pb, 2), 'profit_adj', round(pb, 2), 'days', p_to - p_from + 1,
    'posted', (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
               where l.company_id = p_company and l.account_code = '5960' and e.date between p_from and p_to));
end $function$;

CREATE OR REPLACE FUNCTION public.zakat_post(p_company uuid, p_date date, p_amount numeric, p_memo text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  if coalesce(p_amount, 0) <= 0 then raise exception 'مبلغ الزكاة صفر'; end if;
  perform public.fin2_accounts(p_company);
  return public.post_journal(p_company, p_date, coalesce(nullif(btrim(p_memo), ''), 'مخصص الزكاة التقديري'), 'zakat', null,
    jsonb_build_array(jsonb_build_object('a', '5960', 'd', round(p_amount, 2)), jsonb_build_object('a', '2350', 'c', round(p_amount, 2))));
end $function$;

CREATE OR REPLACE FUNCTION public.bank_quick_post(p_line uuid, p_account text, p_memo text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b public.bank_lines; jid uuid; lid bigint;
begin
  select * into b from public.bank_lines where id = p_line for update;
  if not found then raise exception 'الحركة غير موجودة'; end if;
  perform public.require_fin(b.company_id, 'jepost');
  perform public.need_all_branches(b.company_id);
  if b.status <> 'open' then raise exception 'الحركة مطابقة مسبقا'; end if;
  if not exists(select 1 from public.accounts where company_id = b.company_id and code = p_account and not is_header and code <> b.account_code) then raise exception 'اختر الحساب المقابل'; end if;
  jid := public.post_journal(b.company_id, b.day, coalesce(nullif(btrim(p_memo), ''), b.description, 'حركة بنكية'), 'bank', b.id,
    case when b.amount < 0 then jsonb_build_array(jsonb_build_object('a', p_account, 'd', -b.amount), jsonb_build_object('a', b.account_code, 'c', -b.amount))
         else jsonb_build_array(jsonb_build_object('a', b.account_code, 'd', b.amount), jsonb_build_object('a', p_account, 'c', b.amount)) end);
  select id into lid from public.journal_lines where entry_id = jid and account_code = b.account_code limit 1;
  update public.bank_lines set status = 'posted', journal_line_id = lid where id = b.id;
  return jid;
end $function$;

CREATE OR REPLACE FUNCTION public.recon_lines(p_id uuid)
 RETURNS TABLE(line_id bigint, date date, entry_no text, memo text, debit numeric, credit numeric, cleared boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.bank_recons;
begin
  select * into r from public.bank_recons where id = p_id;
  if not found then raise exception 'التسوية غير موجودة'; end if;
  perform public.require_fin(r.company_id, 'je');
  perform public.need_all_branches(r.company_id);
  return query
  select l.id, e.date, e.no, e.memo, l.debit, l.credit, bc.recon_id is not null
  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
  left join public.bank_cleared bc on bc.line_id = l.id
  where l.company_id = r.company_id and l.account_code = r.account_code and e.date <= r.statement_date and (bc.recon_id is null or bc.recon_id = p_id)
  order by e.date, e.no, l.id;
end $function$;

CREATE OR REPLACE FUNCTION public.recon_save(p_id uuid, p_lines bigint[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.bank_recons; cb numeric;
begin
  select * into r from public.bank_recons where id = p_id for update;
  if not found then raise exception 'التسوية غير موجودة'; end if;
  perform public.require_fin(r.company_id, 'je');
  perform public.need_all_branches(r.company_id);
  if r.status <> 'open' then raise exception 'التسوية مكتملة'; end if;
  delete from public.bank_cleared where recon_id = p_id;
  insert into public.bank_cleared(line_id, recon_id, company_id)
  select l.id, p_id, r.company_id from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
  where l.id = any(coalesce(p_lines, '{}')) and l.company_id = r.company_id and l.account_code = r.account_code and e.date <= r.statement_date
    and not exists(select 1 from public.bank_cleared x where x.line_id = l.id);
  select coalesce(sum(l.debit - l.credit), 0) into cb from public.bank_cleared bc join public.journal_lines l on l.id = bc.line_id
  where bc.company_id = r.company_id and l.account_code = r.account_code;
  return jsonb_build_object('cleared_balance', cb, 'statement_balance', r.statement_balance, 'difference', r.statement_balance - cb);
end $function$;

CREATE OR REPLACE FUNCTION public.recon_totals(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.bank_recons; pr numeric; bk numeric;
begin
  select * into r from public.bank_recons where id = p_id;
  if not found then raise exception 'التسوية غير موجودة'; end if;
  perform public.require_fin(r.company_id, 'je');
  perform public.need_all_branches(r.company_id);
  select coalesce(sum(l.debit - l.credit), 0) into pr from public.bank_cleared bc join public.journal_lines l on l.id = bc.line_id
  where bc.company_id = r.company_id and l.account_code = r.account_code and bc.recon_id <> p_id;
  select coalesce(sum(l.debit - l.credit), 0) into bk from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
  where l.company_id = r.company_id and l.account_code = r.account_code and e.date <= r.statement_date;
  return jsonb_build_object('prior', pr, 'book', bk);
end $function$;

CREATE OR REPLACE FUNCTION public.recon_finish(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.bank_recons; cb numeric;
begin
  select * into r from public.bank_recons where id = p_id for update;
  if not found then raise exception 'التسوية غير موجودة'; end if;
  perform public.require_fin(r.company_id, 'je');
  perform public.need_all_branches(r.company_id);
  if r.status <> 'open' then raise exception 'التسوية مكتملة'; end if;
  select coalesce(sum(l.debit - l.credit), 0) into cb from public.bank_cleared bc join public.journal_lines l on l.id = bc.line_id
  where bc.company_id = r.company_id and l.account_code = r.account_code;
  if abs(cb - r.statement_balance) > 0.004 then raise exception 'الفرق % — يجب أن يساوي الرصيد المطابق رصيد الكشف', r.statement_balance - cb; end if;
  update public.bank_recons set status = 'done', done_at = now() where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.contract_rev_post(p_company uuid, p_date date, p_est jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare bb uuid; det jsonb; d jsonb; lines jsonb := '[]'; rev jsonb := '[]'; a numeric; jid uuid; rid uuid; vid uuid := gen_random_uuid();
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  if p_date is null or p_date > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if exists(select 1 from public.contract_rev_runs where company_id = p_company and date = p_date) then raise exception 'سُجّلت تسوية العقود في هذا التاريخ'; end if;
  perform public.ensure_cfo_accounts(p_company);
  det := public.contract_rev_preview(p_company, p_date, p_est);
  for d in select * from jsonb_array_elements(det) loop
    continue when d ? 'skip';
    a := (d->>'adj')::numeric; bb := (select c.branch_id from public.cost_centers c where c.id = nullif(d->>'cc', '')::uuid);
    if a > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '1260', 'd', a, 'm', d->>'no', 'br', bb), jsonb_build_object('a', '4150', 'c', a, 'cc', d->>'cc', 'm', d->>'no', 'br', bb));
    elsif a < 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '4150', 'd', -a, 'cc', d->>'cc', 'm', d->>'no', 'br', bb), jsonb_build_object('a', '2380', 'c', -a, 'm', d->>'no', 'br', bb)); end if;
    if (d->>'loss')::numeric > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '5964', 'd', (d->>'loss')::numeric, 'cc', d->>'cc', 'm', d->>'no', 'br', bb), jsonb_build_object('a', '2385', 'c', (d->>'loss')::numeric, 'm', d->>'no', 'br', bb)); end if;
  end loop;
  if jsonb_array_length(lines) = 0 then raise exception 'لا توجد فروق تُسجّل'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('a', x->>'a', 'd', x->'c', 'c', x->'d', 'cc', x->'cc', 'm', x->'m', 'br', x->'br')), '[]') into rev from jsonb_array_elements(lines) x;
  jid := public.post_journal(p_company, p_date, 'إيرادات العقود حسب نسبة الإنجاز ' || p_date, 'contract', vid, lines);
  rid := public.post_journal(p_company, p_date + 1, 'عكس تسوية إيرادات العقود ' || p_date, 'contract', vid, rev, jid);
  insert into public.contract_rev_runs(id, company_id, date, details, entry_id, reversal_id) values (vid, p_company, p_date, det, jid, rid);
  return vid;
end $function$;

-- ---------- back-fill of the lines posted before 0272 (idempotent) ----------
-- replace an entry's lines with the same lines split by branch, only when every account and cost centre keeps exactly its debit and credit
-- and no line is held by a bank match, a reconciliation, analytic dimensions or a project milestone
create or replace function public.jl_replace(p_entry uuid, p_new jsonb) returns boolean language plpgsql set search_path = public as $$
declare co uuid;
begin
  if p_new is null or jsonb_typeof(p_new) <> 'array' or jsonb_array_length(p_new) = 0 then return false; end if;
  if exists(select 1 from public.journal_lines l where l.entry_id = p_entry and (l.milestone_id is not null
              or exists(select 1 from public.bank_cleared b where b.line_id = l.id) or exists(select 1 from public.bank_lines b where b.journal_line_id = l.id)
              or exists(select 1 from public.journal_line_dims d where d.line_id = l.id))) then return false; end if;
  if exists(select 1
      from (select account_code a, coalesce(cost_center_id, '00000000-0000-0000-0000-000000000000'::uuid) cc, sum(debit) d, sum(credit) c from public.journal_lines where entry_id = p_entry group by 1, 2) o
      full join (select x->>'a' a, coalesce(nullif(x->>'cc', '')::uuid, '00000000-0000-0000-0000-000000000000'::uuid) cc,
                        sum(round(coalesce((x->>'d')::numeric, 0), 2)) d, sum(round(coalesce((x->>'c')::numeric, 0), 2)) c
                   from jsonb_array_elements(p_new) x where round(coalesce((x->>'d')::numeric, 0), 2) <> 0 or round(coalesce((x->>'c')::numeric, 0), 2) <> 0 group by 1, 2) n
        on n.a = o.a and n.cc = o.cc
     where o.a is null or n.a is null or o.d <> n.d or o.c <> n.c) then return false; end if;
  select company_id into co from public.journal_entries where id = p_entry;
  delete from public.journal_lines where entry_id = p_entry;
  insert into public.journal_lines(entry_id, company_id, account_code, debit, credit, cost_center_id, memo, branch_id)
  select p_entry, co, x->>'a', round(coalesce((x->>'d')::numeric, 0), 2), round(coalesce((x->>'c')::numeric, 0), 2), nullif(x->>'cc', '')::uuid,
         left(nullif(trim(x->>'m'), ''), 200), nullif(x->>'br', '')::uuid
    from jsonb_array_elements(p_new) with ordinality t(x, o)
   where round(coalesce((x->>'d')::numeric, 0), 2) <> 0 or round(coalesce((x->>'c')::numeric, 0), 2) <> 0 order by t.o;
  return true;
end $$;

-- a reversal follows the entry it reverses: the same lines swapped when the original was split, else each line takes the branch of the
-- reversed line with the same account, centre and amounts
create or replace function public.jl_fix_rev(p_rev uuid) returns void language plpgsql set search_path = public as $$
declare o uuid;
begin
  select reverses into o from public.journal_entries where id = p_rev;
  if o is null then return; end if;
  if (select count(*) from public.journal_lines where entry_id = o) <> (select count(*) from public.journal_lines where entry_id = p_rev)
     and public.jl_replace(p_rev, (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'cc', cost_center_id, 'br', branch_id) order by id)
                                      from public.journal_lines where entry_id = o)) then return; end if;
  update public.journal_lines r set branch_id = (select x.branch_id from public.journal_lines x where x.entry_id = o and x.account_code = r.account_code
                                                   and x.cost_center_id is not distinct from r.cost_center_id and x.debit = r.credit and x.credit = r.debit order by x.id limit 1)
   where r.entry_id = p_rev;
end $$;

revoke all on function public.jl_replace(uuid, jsonb), public.jl_fix_rev(uuid) from public, anon, authenticated;

-- the back-fill itself (run once below; callable again by the database owner only, e.g. by the tests)
create or replace function public.journal_branch_backfill() returns jsonb language plpgsql set search_path = public as $$
declare e record; nl jsonb; acc text; n1 int; n2 int := 0;
begin
  alter table public.journal_lines disable trigger jl_immutable;
  alter table public.journal_entries disable trigger je_immutable;
  -- 1. every line of an original entry: its source document's branch, else its cost centre's
  update public.journal_lines l set branch_id = coalesce(s.b, (select c.branch_id from public.cost_centers c where c.id = l.cost_center_id))
    from (select j.id, public.je_source_branch(j.company_id, j.source, j.source_id) b from public.journal_entries j where j.reverses is null and j.source <> 'reversal') s
   where l.entry_id = s.id and l.branch_id is null;
  get diagnostics n1 = row_count;
  -- contract revenue: every line of a project takes the branch of the project's centre (the lines carry the project number as memo)
  update public.journal_lines l set branch_id = (select c.branch_id from public.journal_lines y join public.cost_centers c on c.id = y.cost_center_id
                                                  where y.entry_id = l.entry_id and y.memo is not distinct from l.memo order by y.id limit 1)
    from public.journal_entries j where j.id = l.entry_id and j.source = 'contract' and j.reverses is null and l.branch_id is null;

  -- 2. entries that span branches, rebuilt from their documents
  for e in select j.* from public.journal_entries j where j.reverses is null and j.source in ('payroll','payroll_pay','depreciation','opening','wht','fx') order by j.created_at loop
    nl := null;
    if e.source = 'payroll' and exists(select 1 from public.payroll_runs where id = e.source_id) then nl := public.payroll_je_lines(e.source_id);
    elsif e.source = 'payroll' and exists(select 1 from public.wage_weeks where id = e.source_id) then nl := public.wage_week_je_lines(e.source_id);
    elsif e.source = 'payroll_pay' then
      select account_code into acc from public.journal_lines where entry_id = e.id and credit > 0 order by id limit 1;
      if exists(select 1 from public.payroll_runs where id = e.source_id) then nl := public.payroll_pay_je_lines(e.source_id, acc);
      elsif exists(select 1 from public.wage_weeks where id = e.source_id) then nl := public.wage_week_pay_je_lines(e.source_id, acc); end if;
    elsif e.source = 'depreciation' then
      select jsonb_agg(v.y) into nl from (select f.expense_account ea, f.accum_account aa, public.asset_branch(f.id) b, sum(d.amount) s
                                            from public.asset_depreciation d join public.fixed_assets f on f.id = d.asset_id where d.entry_id = e.id group by 1, 2, 3) s
        cross join lateral (values (jsonb_build_object('a', s.ea, 'd', s.s, 'br', s.b)), (jsonb_build_object('a', s.aa, 'c', s.s, 'br', s.b))) v(y);
    elsif e.source = 'opening' and exists(select 1 from public.opening_batches b where b.id = e.source_id and b.status = 'posted') then
      select coalesce(jsonb_agg(jsonb_build_object('a', l.account_code, 'd', l.debit, 'c', l.credit, 'cc', l.cost_center_id, 'br', l.branch_id) order by l.id), '[]'::jsonb)
          || coalesce((select jsonb_agg(jsonb_build_object('a', '1200', 'd', s.t, 'br', s.b)) from (select branch_id b, sum(total) t from public.sales_invoices
                         where company_id = e.company_id and is_opening and status = 'posted' group by branch_id) s), '[]'::jsonb)
          || coalesce((select jsonb_agg(jsonb_build_object('a', '2100', 'c', s.t, 'br', s.b)) from (select branch_id b, sum(total) t from public.purchase_bills
                         where company_id = e.company_id and is_opening and status = 'posted' group by branch_id) s), '[]'::jsonb)
          || coalesce((select jsonb_agg(jsonb_build_object('a', '1300', 'd', s.t, 'br', s.b)) from (select w.branch_id b, sum(m.value) t from public.stock_moves m
                         left join public.warehouses w on w.id = m.warehouse_id where m.source_id = e.source_id and m.qty > 0 group by w.branch_id) s), '[]'::jsonb)
        into nl from public.journal_lines l where l.entry_id = e.id and l.account_code not in ('1200','2100','1300');
    elsif e.source = 'wht' and e.source_id is null then
      select account_code into acc from public.journal_lines where entry_id = e.id and credit > 0 order by id limit 1;
      nl := public.wht_remit_je_lines(array(select w.id from public.wht_records w where w.remit_entry = e.id), acc);
    elsif e.source = 'fx' then
      nl := public.fx_je_lines((select r.details from public.fx_revaluations r where r.entry_id = e.id));
    end if;
    if nl is not null and public.jl_replace(e.id, nl) then n2 := n2 + 1; end if;
  end loop;

  -- 3. reversals of everything but year closes, oldest first (a reversal of a reversal follows its original)
  for e in select j.id from public.journal_entries j where j.reverses is not null
             and not exists(select 1 from public.journal_entries o where o.id = j.reverses and o.source = 'closing') order by j.created_at loop
    perform public.jl_fix_rev(e.id);
  end loop;

  -- 4. year closes, in order, each from its year's lines by branch; then their reopenings
  for e in select j.id, f.year_start, f.year_end, j.company_id from public.fiscal_closings f join public.journal_entries j on j.id = f.entry_id order by f.year_end, j.created_at loop
    perform public.jl_replace(e.id, public.closing_je_lines(e.company_id, e.year_start, e.year_end));
    perform public.jl_fix_rev(r.id) from public.journal_entries r where r.reverses = e.id;
  end loop;

  -- 5. each entry's branches
  update public.journal_entries j set branch_ids = coalesce(array(select distinct l.branch_id from public.journal_lines l where l.entry_id = j.id and l.branch_id is not null order by 1), '{}')
   where j.branch_ids is distinct from coalesce(array(select distinct l.branch_id from public.journal_lines l where l.entry_id = j.id and l.branch_id is not null order by 1), '{}');
  -- the balance checks of the rewritten entries run now (a deferred trigger event would block re-enabling the guards)
  set constraints all immediate;
  alter table public.journal_lines enable trigger jl_immutable;
  alter table public.journal_entries enable trigger je_immutable;
  return jsonb_build_object('lines', n1, 'split', n2);
end $$;
revoke all on function public.journal_branch_backfill() from public, anon, authenticated;
select public.journal_branch_backfill();
analyze public.journal_lines;
