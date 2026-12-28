-- 0398: the year reports and the change log in big companies (measured on 5,000 employees, a year of attendance and a million log rows). Same figures, same
-- readers: only the way the database reaches them changes.
-- 1. company_analytics over a year: attendance, payroll and leave were asked for again for every employee, five times each (a million and a half index reads);
--    each table is now read once and joined. The profit of the period is the sum of its months, which were computed anyway; the VAT settlements are found
--    once in place of three times; the Nitaqat rule is read once in place of once per employee; an invoice's open amount is computed once in place of six times.
-- 2. pr_year_end: the twelve months and the year so far in one pass, output and input VAT in one pass.
-- 3. waad_usage: the log is counted by person and table first, and the section's name is worked out per table, not per log row.
-- 4. the change log: an index for «one kind of record, newest first» (a rare kind walked the company's whole log), and audit_area folds into the question
--    (a SET clause kept it a call per row, several per row in the table's own rules).
-- 5. these functions are planned for the values asked: a plan kept by a pooled connection for «all records» was used for «one kind» too, and a member limited
--    to branches had his staff list searched row by row.

create or replace function public.zz_c398(p_fn text, p_from text, p_to text, p_new text) returns void language plpgsql set search_path = public as $$
declare o oid; d text; a int; b int;   -- replaces the code from p_from up to (not including) p_to; p_to null = p_from alone
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;   -- already patched
  a := position(p_from in d);
  if a = 0 or (length(d) - length(replace(d, p_from, ''))) / length(p_from) <> 1 then raise exception '0398: %: start not found once: %', p_fn, left(p_from, 80); end if;
  b := case when p_to is null then length(p_from) else position(p_to in substr(d, a)) - 1 end;
  if b < 1 then raise exception '0398: %: end not found: %', p_fn, left(p_to, 80); end if;
  execute left(d, a - 1) || p_new || substr(d, a + b);
end $$;
revoke all on function public.zz_c398(text, text, text, text) from public, anon, authenticated;

/* ================= 1. company_analytics ================= */
select public.zz_c398('company_analytics', 'es uuid[]; bud record;', null, 'es uuid[]; vs uuid[]; mon jsonb; hx record; bud record;');
-- the months first; the period is their sum
select public.zz_c398('company_analytics', 'select * into cur from public.an_pl(p_company, p_from, p_to);', null,
$p$select coalesce(sum(p.revenue), 0) revenue, coalesce(sum(p.expenses), 0) expenses, coalesce(sum(p.cogs), 0) cogs, coalesce(sum(p.payroll), 0) payroll,
           coalesce(jsonb_agg(jsonb_build_object('m', to_char(m, 'YYYY-MM'), 'revenue', p.revenue, 'expenses', p.expenses, 'profit', p.revenue - p.expenses) order by m), '[]') months into cur
      from generate_series(date_trunc('month', p_from), date_trunc('month', p_to), interval '1 month') m
      cross join lateral public.an_pl(p_company, greatest(m::date, p_from), least((m + interval '1 month - 1 day')::date, p_to)) p;$p$);
select public.zz_c398('company_analytics', $p$'months', coalesce((select jsonb_agg(jsonb_build_object('m', to_char(m, 'YYYY-MM'), 'revenue', p.revenue$p$, $p$));
  end if;$p$, $p$'months', cur.months$p$);
-- the VAT settlements once
select public.zz_c398('company_analytics', 'select * into vp from public.vat_period_of(', null, 'vs := array(select public.vat_settlements(p_company));
    select * into vp from public.vat_period_of(');
do $$
declare d text; k text := 'l.entry_id not in (select public.vat_settlements(p_company))';
begin
  select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'company_analytics';
  if (length(d) - length(replace(d, k, ''))) / length(k) not in (0, 3) then raise exception '0398: company_analytics: VAT settlements'; end if;
  execute replace(d, k, 'l.entry_id <> all(vs)');
end $$;
select public.zz_c398('company_analytics', 'where l.company_id = p_company and not public.je_is_opening(j.source, j.reverses) and l.entry_id <> all(vs) and j.date between p_from and p_to)', null,
  $p$where l.company_id = p_company and l.account_code in ('2200','1400') and not public.je_is_opening(j.source, j.reverses) and l.entry_id <> all(vs) and j.date between p_from and p_to)$p$);
-- «offset 0»: the open amount is computed once, not again in every bucket of the ages
select public.zz_c398('company_analytics', 's.date <= p_to and (sc is null or coalesce(s.branch_id = any(sc), false))) q where o > 0', null, 's.date <= p_to and (sc is null or coalesce(s.branch_id = any(sc), false)) offset 0) q where o > 0');
select public.zz_c398('company_analytics', 'b.date <= p_to and (sc is null or coalesce(b.branch_id = any(sc), false))) q where o > 0', null, 'b.date <= p_to and (sc is null or coalesce(b.branch_id = any(sc), false)) offset 0) q where o > 0');
select public.zz_c398('company_analytics', 'public.hr4_nit_rule(c.nit_rules, p_to)', null, '(select public.hr4_nit_rule(x.nit_rules, p_to) from public.companies x where x.id = p_company)');
-- attendance, payroll and leave: one pass each, by employee
select public.zz_c398('company_analytics', 'select count(*) into hc_prev from public.employees', null,
$p$with ta as materialized (select a.employee_id, sum(a.late_min) late, sum(a.ot_min) ot from public.attendance a
                               where a.company_id = p_company and (es is null or a.employee_id = any(es)) and a.day between p_from and p_to group by 1),
         tp as materialized (select l.employee_id, sum(l.gross + l.arrears + l.overtime + l.bonus + l.employer_gosi) cost, sum(l.att_absent_days + l.absence_days) absent
                               from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
                              where pr.company_id = p_company and (es is null or l.employee_id = any(es)) and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to group by 1),
         tq as materialized (select q.employee_id, sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)) d from public.requests q
                              where q.company_id = p_company and (es is null or q.employee_id = any(es)) and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from group by 1)
    select (select round(coalesce(sum(ta.late), 0) / 60.0, 1) from ta) late_hours, (select round(coalesce(sum(ta.ot), 0) / 60.0, 1) from ta) ot_hours,
      coalesce((select jsonb_agg(x order by x->>'name') from (
        select jsonb_build_object('name', coalesce(d.name, '—'), 'name_en', d.name_en,
          'headcount', count(*) filter (where public.at_work(e.hire_date, e.end_date, least(p_to, public.riyadh_today()))),
          'saudi', count(*) filter (where e.is_saudi and public.at_work(e.hire_date, e.end_date, least(p_to, public.riyadh_today()))),
          'leavers', count(*) filter (where public.staff_left(e.end_date, p_from, p_to)),
          'avg_wage', round(avg(e.basic + e.housing + e.transport) filter (where public.at_work(e.hire_date, e.end_date, least(p_to, public.riyadh_today()))), 2),
          'cost', coalesce(sum(tp.cost), 0), 'absent_days', coalesce(sum(tp.absent), 0),
          'late_hours', round(coalesce(sum(ta.late), 0) / 60.0, 1), 'ot_hours', round(coalesce(sum(ta.ot), 0) / 60.0, 1), 'leave_days', coalesce(sum(tq.d), 0)) x
          from public.employees e left join public.departments d on d.id = e.department_id
          left join ta on ta.employee_id = e.id left join tp on tp.employee_id = e.id left join tq on tq.employee_id = e.id
         where e.company_id = p_company and (es is null or e.id = any(es)) and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_from)
         group by d.id, d.name, d.name_en) z), '[]') departments into hx;
    select count(*) into hc_prev from public.employees$p$);
select public.zz_c398('company_analytics', $p$'late_hours', (select round(coalesce(sum(late_min), 0) / 60.0, 1) from public.attendance where company_id$p$, $p$
          + (select coalesce(sum(l.overtime_hours), 0)$p$, $p$'late_hours', hx.late_hours,
      'ot_hours', hx.ot_hours$p$);
select public.zz_c398('company_analytics', $p$r := r || jsonb_build_object('departments', coalesce((select jsonb_agg(x order by x->>'name') from ($p$, $p$
  end if;$p$, $p$r := r || jsonb_build_object('departments', hx.departments);$p$);
alter function public.company_analytics(uuid, date, date, text) set plan_cache_mode = force_custom_plan;

/* ================= 2. pr_year_end ================= */
select public.zz_c398('pr_year_end', 'hist := array(select', 'fc := public.forecast_trend(hist, nm);',
$p$with t as materialized (select date_trunc('month', e.date)::date m, sum(case when a.type = 'rev' then l.credit - l.debit else -(l.debit - l.credit) end) v,
                 sum(case when a.type = 'rev' then l.credit - l.debit else -(l.debit - l.credit) end) filter (where e.date >= fy.fy_from) y
            from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
           where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= least(fy.fy_from, (date_trunc('month', d) - interval '12 months')::date) and e.date <= d group by 1)
  select array(select coalesce((select t.v from t where t.m = g::date), 0)
                 from generate_series(date_trunc('month', d) - interval '12 months', date_trunc('month', d) - interval '1 month', interval '1 month') g order by g),
         coalesce((select sum(t.y) from t), 0) into hist, ytd;
  $p$);
select public.zz_c398('pr_year_end', 'select coalesce(sum(credit - debit), 0) into vo', 'return jsonb_build_object(',
$p$select coalesce(sum(l.credit - l.debit) filter (where l.account_code = '2200'), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1400'), 0) into vo, vi
    from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
   where l.company_id = p_company and l.account_code in ('2200','1400') and not public.je_is_opening(e.source, e.reverses) and l.entry_id not in (select public.vat_settlements(p_company)) and e.date between q0 and d;
  $p$);

/* ================= 3. waad_usage ================= */
select public.zz_c398('waad_usage', 'lg as (select a.actor, case', null, 'lg as materialized (select a.actor, a.n, a.last, case');
select public.zz_c398('waad_usage', 'end md, a.at', 'act as (select actor,', $p$end md
                     from (select z.actor, z.entity, count(*) n, max(z.at) last from public.audit_log z
                            where z.company_id = p_company and z.at >= now() - make_interval(days => d) and z.actor is not null group by 1, 2) a),
               $p$);
select public.zz_c398('waad_usage', 'act as (select actor, count(*) n, max(at) last from lg group by 1)', null, 'act as (select actor, sum(n)::bigint n, max(last) last from lg group by 1)');
select public.zz_c398('waad_usage', '(select md, count(*) n from lg where actor in', null, '(select md, sum(n)::bigint n from lg where actor in');
select public.zz_c398('waad_usage', '(select lg.md, count(*) n from lg join mem mm', null, '(select lg.md, sum(lg.n)::bigint n from lg join mem mm');

/* ================= 4. the change log ================= */
create index if not exists audit_log_co_entity_at on public.audit_log(company_id, entity, at desc);
-- no table, no other function, built-in operators only: without a search_path of its own it is written into the question (as audit_key, 0390)
create or replace function public.audit_area(p_entity text) returns text language sql immutable as $$
  select case when p_entity in ('gov_member_links','gov_eval_answers','gov_link_otps','gov_link_sessions') or p_entity like 'wb\_%' then 'never'
              when p_entity in ('gov_team','legal_team') then null
              when p_entity like 'gov\_%' or p_entity like 'strat\_%' or p_entity in ('share_holders','share_moves','doa_rules') then 'gov'
              when p_entity like 'legal\_%' or p_entity like 'law\_firm%' then 'legal' end $$;
alter function public.field_changes_page(uuid, date, date, text, text, timestamptz, bigint, int) set plan_cache_mode = force_custom_plan;
alter function public.field_changes(uuid, date, date, text, text) set plan_cache_mode = force_custom_plan;

drop function public.zz_c398(text, text, text, text);
