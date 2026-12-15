-- 0264: full review 2026-12-15, platform area (medium findings).
-- Sales reps by branch: a member limited to some branches (0138) sees sales, returns, collections and quotes only from documents of
-- those branches, whoever the rep is (the document's branch decides, as the sales_invoices / payments / sales_orders policies do).
-- pr_reps (0167) had no branch rule at all; rep_list / rep_360 (0143) checked the rep's own branch and then counted his documents
-- in every branch (previous review WAD-10, partial). A rep of another branch who sold in an allowed branch is listed with those sales
-- only; his target, customers, opportunities and activities (which carry no branch) stay with the members who may see his branch.
-- The scope is read once per call (branch_scope: null = no limit), never a definer function per row (0219).

-- net sales (before VAT, after returns) of one rep, documents of the given branches only (null = every branch); a return counts in the
-- branch of the invoice it returns
create or replace function public.rep_net_sales(p_company uuid, p_emp uuid, p_from date, p_to date, p_scope uuid[]) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select sum(s.subtotal) from public.sales_invoices s where s.company_id = p_company and s.sales_rep_id = p_emp and s.status = 'posted'
                     and not s.is_opening and s.date between p_from and p_to and (p_scope is null or coalesce(s.branch_id = any(p_scope), false))), 0)
       - coalesce((select sum(n.subtotal) from public.credit_notes n join public.sales_invoices s on s.id = n.doc_id
                    where n.company_id = p_company and n.kind = 'sales' and s.sales_rep_id = p_emp and n.date between p_from and p_to
                      and (p_scope is null or coalesce(s.branch_id = any(p_scope), false))), 0)
$$;
revoke all on function public.rep_net_sales(uuid, uuid, date, date, uuid[]) from public, anon, authenticated;

-- the leaderboard
create or replace function public.rep_list(p_company uuid, p_from date, p_to date)
returns table(employee_id uuid, emp_no text, name text, sales numeric, invoices bigint, collected numeric, target numeric, achievement numeric,
              customers bigint, open_leads bigint, pipeline numeric, won bigint, lost bigint)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare sc uuid[];
begin
  if not public.fin_can(p_company, 'sales') then raise exception 'أداء المندوبين لإدارة المبيعات' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'تحقق من التواريخ'; end if;
  sc := public.branch_scope(p_company);
  return query
  with lu as (select l.*, m.employee_id emp from public.crm_leads l left join public.members m on m.company_id = l.company_id and m.user_id = l.owner_id where l.company_id = p_company),
  reps as (select s.sales_rep_id id from public.sales_invoices s where s.company_id = p_company and s.sales_rep_id is not null and s.date between p_from and p_to
             and (sc is null or coalesce(s.branch_id = any(sc), false))
           union select t.employee_id from public.sales_targets t where t.company_id = p_company and t.month between date_trunc('month', p_from)::date and p_to
           union select p.sales_rep_id from public.parties p where p.company_id = p_company and p.sales_rep_id is not null
           union select lu.emp from lu where lu.emp is not null and lu.stage not in ('won','lost')),
  -- ein: the rep himself is in an allowed branch (his target, customers and opportunities are shown)
  r2 as (select r.id, (sc is null or coalesce(e.branch_id = any(sc), false) or coalesce(r.id = public.my_employee(p_company), false)) ein
           from reps r join public.employees e on e.id = r.id and e.company_id = p_company where r.id is not null),
  t as (select r2.id, r2.ein, public.rep_net_sales(p_company, r2.id, p_from, p_to, sc) net,
               case when r2.ein then (select coalesce(sum(x.amount), 0) from public.sales_targets x where x.company_id = p_company and x.employee_id = r2.id
                                       and x.month between date_trunc('month', p_from)::date and p_to) end tgt,
               (select count(*) from public.sales_invoices s where s.company_id = p_company and s.sales_rep_id = r2.id and s.status = 'posted' and not s.is_opening
                  and s.date between p_from and p_to and (sc is null or coalesce(s.branch_id = any(sc), false))) n_inv
          from r2)
  select e.id, e.emp_no, e.full_name, t.net, t.n_inv,
    coalesce((select sum(y.amount) from public.payments y left join public.sales_invoices s on s.id = y.invoice_id join public.parties p on p.id = y.party_id
               where y.company_id = p_company and y.direction = 'in' and y.date between p_from and p_to
                 and (sc is null or coalesce(y.branch_id = any(sc), false))
                 and (s.sales_rep_id = e.id or (y.invoice_id is null and p.sales_rep_id = e.id))), 0),
    t.tgt, case when t.tgt > 0 then round(100 * t.net / t.tgt, 1) end,
    case when t.ein then (select count(*) from public.parties p where p.company_id = p_company and p.sales_rep_id = e.id and p.kind = 'customer') else 0 end,
    case when t.ein then (select count(*) from lu where lu.emp = e.id and lu.stage not in ('won','lost')) else 0 end,
    case when t.ein then coalesce((select sum(lu.value * coalesce(lu.probability, 50) / 100.0) from lu where lu.emp = e.id and lu.stage not in ('won','lost')), 0) else 0 end,
    case when t.ein then (select count(*) from lu where lu.emp = e.id and lu.stage = 'won' and lu.closed_at::date between p_from and p_to) else 0 end,
    case when t.ein then (select count(*) from lu where lu.emp = e.id and lu.stage = 'lost' and lu.closed_at::date between p_from and p_to) else 0 end
  from t join public.employees e on e.id = t.id
  where t.ein or t.n_inv > 0
  order by t.net desc, e.full_name;
end $$;

-- one rep's file: the rep himself sees all his own documents; a manager limited to branches sees the documents of those branches,
-- and the rep's personal side (job, hire date, target, commission, opportunities, activities) only if the rep is in one of them
create or replace function public.rep_360(p_company uuid, p_emp uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; net numeric; tgt numeric; pct numeric; m date; trend jsonb := '[]'; s_from date; sc uuid[]; ein boolean; self boolean;
begin
  self := coalesce(p_emp = public.my_employee(p_company), false);
  if not (public.fin_can(p_company, 'sales') or self) then raise exception 'ملف المندوب لإدارة المبيعات أو المندوب نفسه' using errcode = '42501'; end if;
  select * into e from public.employees where id = p_emp and company_id = p_company;
  if not found then raise exception 'الموظف غير موجود'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'تحقق من التواريخ'; end if;
  sc := case when self then null else public.branch_scope(p_company) end;
  ein := sc is null or coalesce(e.branch_id = any(sc), false);
  if not ein and not exists(select 1 from public.sales_invoices s where s.company_id = p_company and s.sales_rep_id = p_emp and coalesce(s.branch_id = any(sc), false)) then
    raise exception 'الموظف غير موجود'; end if;
  net := public.rep_net_sales(p_company, p_emp, p_from, p_to, sc);
  if ein then
    select coalesce(sum(amount), 0), max(commission_pct) into tgt, pct from public.sales_targets
     where company_id = p_company and employee_id = p_emp and month between date_trunc('month', p_from)::date and p_to;
  end if;
  -- the last 12 months up to p_to: net sales against target
  s_from := (date_trunc('month', p_to) - interval '11 months')::date;
  for m in select generate_series(s_from, date_trunc('month', p_to)::date, interval '1 month')::date loop
    trend := trend || jsonb_build_object('month', to_char(m, 'YYYY-MM'), 'sales', public.rep_net_sales(p_company, p_emp, m, (m + interval '1 month - 1 day')::date, sc),
      'target', case when ein then coalesce((select amount from public.sales_targets where company_id = p_company and employee_id = p_emp and month = m), 0) else 0 end);
  end loop;
  return jsonb_build_object(
    'employee', jsonb_build_object('id', e.id, 'name', e.full_name, 'emp_no', e.emp_no, 'job', case when ein then e.job_title end, 'hire_date', case when ein then e.hire_date end),
    'sales', net, 'target', tgt, 'achievement', case when tgt > 0 then round(100 * net / tgt, 1) end,
    'commission_pct', pct, 'commission_est', case when pct is not null then round(net * pct / 100, 2) end,
    'invoices', (select count(*) from public.sales_invoices s where s.company_id = p_company and s.sales_rep_id = p_emp and s.status = 'posted' and not s.is_opening and s.date between p_from and p_to
                   and (sc is null or coalesce(s.branch_id = any(sc), false))),
    'gross', coalesce((select sum(s.total) from public.sales_invoices s where s.company_id = p_company and s.sales_rep_id = p_emp and s.status = 'posted' and not s.is_opening and s.date between p_from and p_to
                        and (sc is null or coalesce(s.branch_id = any(sc), false))), 0),
    'returns', coalesce((select sum(n.subtotal) from public.credit_notes n join public.sales_invoices s on s.id = n.doc_id where n.company_id = p_company and n.kind = 'sales' and s.sales_rep_id = p_emp and n.date between p_from and p_to
                          and (sc is null or coalesce(s.branch_id = any(sc), false))), 0),
    'collected', coalesce((select sum(y.amount) from public.payments y left join public.sales_invoices s on s.id = y.invoice_id join public.parties p on p.id = y.party_id
                            where y.company_id = p_company and y.direction = 'in' and y.date between p_from and p_to
                              and (sc is null or coalesce(y.branch_id = any(sc), false))
                              and (s.sales_rep_id = p_emp or (y.invoice_id is null and p.sales_rep_id = p_emp))), 0),
    -- still owed on his invoices (all dates): total − payments on the invoice − returns on it
    'open', coalesce((select sum(greatest(s.total - coalesce((select sum(y.amount) from public.payments y where y.invoice_id = s.id), 0)
                                     - coalesce((select sum(n.total) from public.credit_notes n where n.doc_id = s.id and n.kind = 'sales'), 0), 0))
                        from public.sales_invoices s where s.company_id = p_company and s.sales_rep_id = p_emp and s.status = 'posted'
                         and (sc is null or coalesce(s.branch_id = any(sc), false))), 0),
    'overdue', coalesce((select sum(greatest(s.total - coalesce((select sum(y.amount) from public.payments y where y.invoice_id = s.id), 0)
                                     - coalesce((select sum(n.total) from public.credit_notes n where n.doc_id = s.id and n.kind = 'sales'), 0), 0))
                        from public.sales_invoices s where s.company_id = p_company and s.sales_rep_id = p_emp and s.status = 'posted' and s.due_date < current_date
                         and (sc is null or coalesce(s.branch_id = any(sc), false))), 0),
    'quotes', (select count(*) from public.sales_orders o where o.company_id = p_company and o.sales_rep_id = p_emp and o.created_at::date between p_from and p_to
                 and (sc is null or coalesce(o.branch_id = any(sc), false))),
    'quotes_won', (select count(*) from public.sales_orders o where o.company_id = p_company and o.sales_rep_id = p_emp and o.created_at::date between p_from and p_to
                     and (sc is null or coalesce(o.branch_id = any(sc), false))
                     and exists(select 1 from public.sales_invoices s where s.order_id = o.id and s.status = 'posted')),
    'customers', case when ein then (select count(*) from public.parties p where p.company_id = p_company and p.sales_rep_id = p_emp and p.kind = 'customer') else 0 end,
    'trend', trend,
    'top_customers', coalesce((select jsonb_agg(z order by z.sales desc) from (
        select p.id, p.name, sum(s.subtotal) sales, count(*) n from public.sales_invoices s join public.parties p on p.id = s.party_id
         where s.company_id = p_company and s.sales_rep_id = p_emp and s.status = 'posted' and not s.is_opening and s.date between p_from and p_to
           and (sc is null or coalesce(s.branch_id = any(sc), false))
         group by p.id, p.name order by sum(s.subtotal) desc limit 8) z), '[]'),
    'leads', case when ein then coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'no', l.no, 'title', l.title, 'stage', l.stage, 'value', l.value, 'probability', l.probability,
                         'expected_close', l.expected_close) order by l.expected_close nulls last)
                        from public.crm_leads l join public.members mm on mm.company_id = l.company_id and mm.user_id = l.owner_id
                       where l.company_id = p_company and mm.employee_id = p_emp and l.stage not in ('won','lost')), '[]') else '[]' end,
    'won', case when ein then (select count(*) from public.crm_leads l join public.members mm on mm.company_id = l.company_id and mm.user_id = l.owner_id
             where l.company_id = p_company and mm.employee_id = p_emp and l.stage = 'won' and l.closed_at::date between p_from and p_to) else 0 end,
    'lost', case when ein then (select count(*) from public.crm_leads l join public.members mm on mm.company_id = l.company_id and mm.user_id = l.owner_id
             where l.company_id = p_company and mm.employee_id = p_emp and l.stage = 'lost' and l.closed_at::date between p_from and p_to) else 0 end,
    'activities_done', case when ein then (select count(*) from public.crm_activities a join public.members mm on mm.company_id = a.company_id and mm.user_id = a.user_id
                         where a.company_id = p_company and mm.employee_id = p_emp and a.done and a.done_at::date between p_from and p_to) else 0 end,
    'activities_late', case when ein then (select count(*) from public.crm_activities a join public.members mm on mm.company_id = a.company_id and mm.user_id = a.user_id
                         where a.company_id = p_company and mm.employee_id = p_emp and not a.done and a.due_at < now()) else 0 end,
    'recent', coalesce((select jsonb_agg(z order by z.date desc, z.no desc) from (
        select s.id, s.no, s.date, s.total, p.name party from public.sales_invoices s join public.parties p on p.id = s.party_id
         where s.company_id = p_company and s.sales_rep_id = p_emp and s.status = 'posted' and not s.is_opening
           and (sc is null or coalesce(s.branch_id = any(sc), false)) order by s.date desc, s.no desc limit 10) z), '[]'));
end $$;

-- reps' month-end projection (0167): the same branch rule; the nightly run (pr_sys, no signed-in user) sees every branch
create or replace function public.pr_reps(p_company uuid) returns table(employee_id uuid, name text, so_far numeric, projected numeric, target numeric, reach numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today(); m0 date := date_trunc('month', d)::date; f numeric; sc uuid[];
begin
  if not public.pr_g_sales(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := case when public.pr_sys() then null else public.branch_scope(p_company) end;
  f := extract(day from (m0 + interval '1 month - 1 day'))::numeric / greatest(d - m0 + 1, 1);
  return query
  with r as (
    select e.id, e.full_name, case when sc is null or coalesce(e.branch_id = any(sc), false) then t.amount end tgt
      from public.employees e left join public.sales_targets t on t.employee_id = e.id and t.month = m0
     where e.company_id = p_company
       and (((sc is null or coalesce(e.branch_id = any(sc), false)) and t.amount is not null)
            or exists(select 1 from public.sales_invoices s where s.company_id = p_company and s.sales_rep_id = e.id and s.date >= m0
                        and (sc is null or coalesce(s.branch_id = any(sc), false))))),
  n as (select r.*, public.rep_net_sales(p_company, r.id, m0, d, sc) net from r)
  select n.id, n.full_name, round(n.net, 2), round(n.net * f, 2), n.tgt, case when n.tgt > 0 then round(100 * n.net * f / n.tgt, 1) end
    from n order by 4 desc;
end $$;

-- Rasheed's unanswered questions (0254) are kept for the owner without the asker's name; long numbers (ID, iqama, mobile, IBAN,
-- 8 digits or more, spaces or dashes between them allowed, Arabic-Indic digits too) are hidden before saving, so a question cannot
-- carry them to the owner. The panel and the privacy policy now say so (review 2026-12-15).
create or replace function public.assistant_mask(p text) returns text
language sql immutable set search_path = public as $$
  select regexp_replace(coalesce(p, ''), '[0-9٠-٩۰-۹](?:[ -]?[0-9٠-٩۰-۹]){7,}', '•••', 'g')
$$;
revoke all on function public.assistant_mask(text) from public, anon, authenticated;
create or replace function public.assistant_miss_add(p_company uuid, p_q text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(trim(coalesce(p_q, ''))) < 2 then return; end if;
  insert into public.assistant_misses(company_id, q) values (p_company, left(public.assistant_mask(regexp_replace(trim(p_q), '\s+', ' ', 'g')), 300));
  delete from public.assistant_misses where company_id = p_company and at < now() - interval '90 days';
end $$;
revoke all on function public.assistant_miss_add(uuid, text) from public, anon;
grant execute on function public.assistant_miss_add(uuid, text) to authenticated;
update public.assistant_misses set q = public.assistant_mask(q) where q ~ '[0-9٠-٩۰-۹](?:[ -]?[0-9٠-٩۰-۹]){7,}';
