-- 0342: «المجاني المتبقي» chunk f6 (owner 2026-12-23): finance, reports and projects
--  1. hr_kpi_ref: ONE definition of headcount, turnover and Saudization that the five HR indicator screens all read
--  2. ask_money_sum: Rasheed's «how much did we sell» summed inside the database, before VAT and net of returns, like the dashboards
--  3. fs_ifrs_elements / fs_xbrl_suggest: suggested IFRS Taxonomy elements for the default statement lines (Qawaim is built on the
--     IFRS Taxonomy: IFRS Foundation, Saudi Arabia filing profile, 2015), each one still to verify against the platform
--  4. rd_cap_assess: the six conditions of IAS 38 ¶57 shown, evidenced and approved (maker-checker) before development costs are
--     capitalised; IFRS for SMEs (section 18 ¶18.14) expenses all research and development, so capitalisation is refused there

-- ================= 1. HR indicators: one reference =================
-- headcount = on staff on the last day (hired on or before it, not ended before it)
-- turnover  = leavers in the period ÷ average headcount × 100; the average is taken on the first day, every month end inside the
--             period and the last day (so a company that grew or shrank in the year is not judged by two points only)
-- Saudization = Nitaqat's weighted ratio on the last day (the same rule as nit_now / the Nitaqat screen); the raw count is beside it
create or replace function public.hr_kpi_ref(p_company uuid, p_from date default null, p_to date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t date := coalesce(p_to, public.riyadh_today()); f date := coalesce(p_from, coalesce(p_to, public.riyadh_today()) - 364);
        sc uuid[]; s date; hs numeric := 0; ns int := 0; hc0 int; hc1 int; lv int; jn int; sa int; nit record;
begin
  -- the same readers as the HR dashboard (hr_dashboard: owner, admin, HR, finance) and whoever may read staff (hr_emp)
  if not (coalesce(public.has_role(p_company, array['owner','admin','hr','finance']), false) or coalesce(public.fin_can(p_company, 'hr_emp'), false)) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t < f or t - f > 1096 then raise exception 'حدد فترة لا تزيد على ثلاث سنوات'; end if;
  sc := public.branch_scope(p_company);
  for s in select d from (select f d union select (date_trunc('month', g) + interval '1 month - 1 day')::date from generate_series(f::timestamp, t::timestamp, interval '1 month') g union select t) q
            where d between f and t order by d loop
    hs := hs + (select count(*) from public.employees e where e.company_id = p_company and e.hire_date <= s and (e.end_date is null or e.end_date >= s)
                  and (sc is null or coalesce(e.branch_id = any(sc), false)));
    ns := ns + 1;
  end loop;
  select count(*) filter (where e.hire_date <= f and (e.end_date is null or e.end_date >= f)),
         count(*) filter (where e.hire_date <= t and (e.end_date is null or e.end_date >= t)),
         count(*) filter (where e.end_date between f and t),
         count(*) filter (where e.hire_date between f and t),
         count(*) filter (where e.is_saudi and e.hire_date <= t and (e.end_date is null or e.end_date >= t))
    into hc0, hc1, lv, jn, sa
    from public.employees e where e.company_id = p_company and (sc is null or coalesce(e.branch_id = any(sc), false));
  select coalesce(sum(public.hr4_nit_w(e.is_saudi, e.basic + e.housing, e.nit_cat, public.hr4_nit_rule(c.nit_rules, t))), 0) w,
         coalesce(sum(public.hr4_nit_t(e.nit_cat, c.nit_rules)), 0) tt into nit
    from public.employees e join public.companies c on c.id = e.company_id
   where e.company_id = p_company and e.hire_date <= t and (e.end_date is null or e.end_date >= t)
     and (e.is_saudi or c.nit_other_sponsor or coalesce(e.sponsorship, '') not in ('other', 'ajeer', 'family'))
     and (sc is null or coalesce(e.branch_id = any(sc), false));
  return jsonb_build_object('from', f, 'to', t, 'headcount', hc1, 'headcount_start', hc0, 'avg_headcount', case when ns > 0 then round(hs / ns, 1) else 0 end,
    'samples', ns, 'leavers', lv, 'joiners', jn,
    'turnover', case when hs > 0 then round(lv / (hs / ns) * 100, 1) else 0 end,
    'turnover_annual', case when hs > 0 then round(lv / (hs / ns) * 100 * 365.0 / (t - f + 1), 1) else 0 end,
    'saudi', sa, 'nit_w', nit.w, 'nit_t', nit.tt, 'nit_pct', case when nit.tt > 0 then round(nit.w / nit.tt * 100, 1) end,
    'branches', sc is not null, 'def', 'v1');
end $$;
revoke all on function public.hr_kpi_ref(uuid, date, date) from public, anon;
grant execute on function public.hr_kpi_ref(uuid, date, date) to authenticated;

-- ================= 2. Rasheed: money questions summed in the database =================
-- sales / purchases: posted documents before VAT (subtotal), the returns (credit notes) of the same documents dated in the period
-- taken off for «net»; collections: receipts. Branch rules as the dashboards (branch_ok); the departments' rule as their screens.
create or replace function public.ask_money_sum(p_company uuid, p_kind text, p_from date, p_to date, p_party uuid default null, p_branch uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v numeric := 0; n int := 0; cn numeric := 0; ok boolean;
begin
  if p_kind not in ('sales', 'purch', 'coll') then raise exception 'نوع غير معروف' using errcode = '22023'; end if;
  -- the permission first: an outsider learns nothing, not even which inputs are wrong
  ok := coalesce(public.fin_can(p_company, 'reports'), false) or (p_kind = 'sales' and coalesce(public.fin_can(p_company, 'sales'), false))
        or (p_kind = 'purch' and coalesce(public.fin_can(p_company, 'purch'), false));
  if not ok then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 3660 then raise exception 'حدد الفترة'; end if;
  if p_kind = 'sales' then
    select coalesce(sum(subtotal), 0), count(*) into v, n from public.sales_invoices
     where company_id = p_company and status = 'posted' and date between p_from and p_to and public.branch_ok(company_id, branch_id)
       and (p_branch is null or branch_id = p_branch) and (p_party is null or party_id = p_party);
    select coalesce(sum(c.subtotal), 0) into cn from public.credit_notes c join public.sales_invoices x on x.id = c.doc_id
     where c.company_id = p_company and c.kind = 'sales' and c.date between p_from and p_to and x.company_id = p_company and public.branch_ok(x.company_id, x.branch_id)
       and (p_branch is null or x.branch_id = p_branch) and (p_party is null or c.party_id = p_party);
  elsif p_kind = 'purch' then
    select coalesce(sum(subtotal), 0), count(*) into v, n from public.purchase_bills
     where company_id = p_company and status = 'posted' and date between p_from and p_to and public.branch_ok(company_id, branch_id)
       and (p_branch is null or branch_id = p_branch) and (p_party is null or party_id = p_party);
    select coalesce(sum(c.subtotal), 0) into cn from public.credit_notes c join public.purchase_bills x on x.id = c.doc_id
     where c.company_id = p_company and c.kind = 'purchase' and c.date between p_from and p_to and x.company_id = p_company and public.branch_ok(x.company_id, x.branch_id)
       and (p_branch is null or x.branch_id = p_branch) and (p_party is null or c.party_id = p_party);
  else
    select coalesce(sum(amount), 0), count(*) into v, n from public.payments
     where company_id = p_company and direction = 'in' and date between p_from and p_to and public.branch_ok(company_id, branch_id)
       and (p_branch is null or branch_id = p_branch) and (p_party is null or party_id = p_party);
  end if;
  return jsonb_build_object('v', round(v, 2), 'n', n, 'returns', round(cn, 2), 'net', round(v - cn, 2));
end $$;
revoke all on function public.ask_money_sum(uuid, text, date, date, uuid, uuid) from public, anon;
grant execute on function public.ask_money_sum(uuid, text, date, date, uuid, uuid) to authenticated;

-- ================= 3. XBRL: suggested IFRS Taxonomy elements =================
-- element names of the IFRS Taxonomy («ifrs-full»); lines whose content has no single element (prepayments and other receivables,
-- trade payables, accruals) are left for the company to choose. Zakat has no IFRS element of its own: income tax is suggested, to verify.
create or replace function public.fs_ifrs_elements() returns table(code text, element text) language sql immutable set search_path = public as $$
  values ('CASH','CashAndCashEquivalents'), ('DEPOSITS','ShorttermDepositsNotClassifiedAsCashEquivalents'), ('AR','CurrentTradeReceivables'),
         ('CONTRACT_AST','CurrentContractAssets'), ('INVENTORY','Inventories'), ('PPE','PropertyPlantAndEquipment'), ('CWIP','ConstructionInProgress'),
         ('ROU','RightofuseAssets'), ('NCA_OTHER','OtherNoncurrentAssets'), ('CONTRACT_LIAB','CurrentContractLiabilities'), ('TAX_PAY','CurrentTaxLiabilities'),
         ('LOANS','LongtermBorrowings'), ('LEASE_LIAB','NoncurrentLeaseLiabilities'), ('EOS','NoncurrentProvisionsForEmployeeBenefits'),
         ('NCL_OTHER','OtherNoncurrentLiabilities'), ('CAPITAL','IssuedCapital'), ('RESERVES','OtherReserves'), ('RETAINED','RetainedEarnings'),
         ('OCI_RES','AccumulatedOtherComprehensiveIncome'), ('EQ_OTHER','OtherEquityInterest'), ('REVENUE','Revenue'), ('COGS','CostOfSales'),
         ('SELLING','DistributionCosts'), ('ADMIN','AdministrativeExpense'), ('DEPREC','DepreciationAndAmortisationExpense'), ('OTHER_INC','OtherIncome'),
         ('OTHER_EXP','OtherExpenseByFunction'), ('IMPAIR','ImpairmentLossImpairmentGainAndReversalOfImpairmentLossDeterminedInAccordanceWithIFRS9'),
         ('FIN_INC','FinanceIncome'), ('FIN_COST','FinanceCosts'), ('ZAKAT','IncomeTaxExpenseContinuingOperations')
$$;
revoke all on function public.fs_ifrs_elements() from public, anon;
grant execute on function public.fs_ifrs_elements() to authenticated;

-- fills only the lines that have no element yet; returns how many were filled
create or replace function public.fs_xbrl_suggest(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.require_fin(p_company, 'coa');
  perform public.fs_seed(p_company);
  update public.fs_lines f set xbrl = e.element from public.fs_ifrs_elements() e
   where f.company_id = p_company and f.code = e.code and f.xbrl is null;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.fs_xbrl_suggest(uuid) from public, anon;
grant execute on function public.fs_xbrl_suggest(uuid) to authenticated;

-- ================= 4. R&D: the IAS 38 ¶57 assessment before capitalisation =================
create table if not exists public.rd_cap_assess (
  project_id uuid primary key references public.projects(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  framework text not null default 'ifrs' check (framework in ('ifrs', 'ifrs_sme')),
  -- {"a": {"ok": true, "note": "…"}, … "f": {…}}: a technical feasibility, b intention to complete, c ability to use or sell,
  -- d probable future economic benefits, e adequate resources, f reliable measurement (IAS 38 ¶57 (a)–(f))
  criteria jsonb not null default '{}',
  status text not null default 'draft' check (status in ('draft', 'approved', 'withdrawn')),
  saved_by uuid default auth.uid(), saved_at timestamptz not null default now(),
  approved_by uuid, approved_at timestamptz, note text check (note is null or length(note) <= 2000)
);
create index if not exists rd_cap_assess_company on public.rd_cap_assess(company_id);
alter table public.rd_cap_assess enable row level security;
revoke all on public.rd_cap_assess from anon, authenticated;
grant select on public.rd_cap_assess to authenticated;
drop policy if exists rd_cap_assess_r on public.rd_cap_assess;
create policy rd_cap_assess_r on public.rd_cap_assess for select using (company_id in (select public.perm_cos('je')) or company_id in (select public.perm_cos('proj'))
  or company_id in (select public.role_cos(array['owner','admin'])));

create or replace function public.rd_cap_ok(c jsonb) returns boolean language sql immutable set search_path = public as $$
  select coalesce(bool_and(coalesce((c->k->>'ok')::boolean, false) and length(btrim(coalesce(c->k->>'note', ''))) >= 10), false) from unnest(array['a','b','c','d','e','f']) k
$$;
revoke all on function public.rd_cap_ok(jsonb) from public, anon, authenticated;

-- saved by finance (journal right); a change sends an approved assessment back to draft
create or replace function public.rd_cap_assess_save(p_project uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare p public.projects; fw text := coalesce(p_doc->>'framework', 'ifrs'); cr jsonb := coalesce(p_doc->'criteria', '{}');
begin
  select * into p from public.projects where id = p_project;
  if not found then raise exception 'المشروع غير موجود'; end if;
  perform public.require_fin(p.company_id, 'je');
  if not p.rd then raise exception 'المشروع ليس مشروع بحث وتطوير'; end if;
  if fw not in ('ifrs', 'ifrs_sme') then raise exception 'إطار غير معروف'; end if;
  if jsonb_typeof(cr) <> 'object' or length(cr::text) > 12000 then raise exception 'بيانات غير صحيحة'; end if;
  insert into public.rd_cap_assess(project_id, company_id, framework, criteria, status, note)
  values (p.id, p.company_id, fw, cr, 'draft', nullif(btrim(p_doc->>'note'), ''))
  on conflict (project_id) do update set framework = excluded.framework, criteria = excluded.criteria, status = 'draft', note = excluded.note,
    saved_by = auth.uid(), saved_at = now(), approved_by = null, approved_at = null;
end $$;
revoke all on function public.rd_cap_assess_save(uuid, jsonb) from public, anon;
grant execute on function public.rd_cap_assess_save(uuid, jsonb) to authenticated;

-- approved by the owner or an admin who did not save it; every condition met with its evidence, and not under IFRS for SMEs
create or replace function public.rd_cap_assess_approve(p_project uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a public.rd_cap_assess;
begin
  select * into a from public.rd_cap_assess where project_id = p_project for update;
  if not found then raise exception 'لا يوجد تقييم لهذا المشروع'; end if;
  if not coalesce(public.has_role(a.company_id, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- maker-checker; an owner who runs the company alone (no other owner/admin) approves his own (sole_owner_ok, 0319)
  if a.saved_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(a.company_id, array['owner','admin']), false) then raise exception 'يعتمده غير من حفظه'; end if;
  if a.framework = 'ifrs_sme' then raise exception 'المعيار الدولي للمنشآت الصغيرة والمتوسطة (الفقرة 18.14) يجعل البحث والتطوير مصروفا'; end if;
  if not public.rd_cap_ok(a.criteria) then raise exception 'الشروط الستة كلها مطلوبة مع دليل لكل شرط (10 أحرف على الأقل)'; end if;
  update public.rd_cap_assess set status = 'approved', approved_by = auth.uid(), approved_at = now() where project_id = p_project;
end $$;
revoke all on function public.rd_cap_assess_approve(uuid) from public, anon;
grant execute on function public.rd_cap_assess_approve(uuid) to authenticated;

-- a capitalisation needs the approved assessment (checked on the row rd_capitalise writes, so the function itself is unchanged)
create or replace function public.rd_caps_ias38_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.rd_cap_assess a where a.project_id = new.project_id and a.status = 'approved' and a.framework = 'ifrs' and public.rd_cap_ok(a.criteria)) then
    raise exception 'اعتمد تقييم شروط الرسملة (معيار المحاسبة الدولي 38، الفقرة 57) لهذا المشروع أولا';
  end if;
  return new;
end $$;
revoke all on function public.rd_caps_ias38_guard() from public, anon, authenticated;
drop trigger if exists rd_caps_ias38_guard on public.rd_caps;
create trigger rd_caps_ias38_guard before insert on public.rd_caps for each row execute function public.rd_caps_ias38_guard();

do $$ begin
  execute 'drop trigger if exists a0_ro_guard on public.rd_cap_assess';
  execute 'create trigger a0_ro_guard before insert or update or delete on public.rd_cap_assess for each row execute function public.ro_guard()';
  execute 'drop trigger if exists audit_rd_cap_assess on public.rd_cap_assess';
  execute 'create trigger audit_rd_cap_assess after insert or update or delete on public.rd_cap_assess for each row execute function public.audit_trigger()';
end $$;
