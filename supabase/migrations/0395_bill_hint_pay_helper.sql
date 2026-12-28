-- 0395: two helpers made of rules and arithmetic only (nothing leaves the database, nothing is written, sent or approved by itself).
-- 1. bill_hint: what the company's own posted bills of a supplier say about the next one: the account of its lines without an item, the VAT, the cost
--    centre, the days to pay, the usual amount and the last price of each item.
-- 2. pay_help: every check of a draft payroll in one call, set by set, with the figures behind each finding; HR marks a finding «checked» with a note,
--    and the mark stops counting when the figures change. The rules of approval stay as they are (payroll_stale_stop still refuses by itself).

-- ---------- 1. the supplier's earlier bills ----------
-- a suggestion needs at least two earlier uses and 60% of the bills read; the last ten bills are read. Rights and branches are the bill form's own
create or replace function public.bill_hint(p_company uuid, p_party uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o jsonb;
begin
  perform public.require_fin(p_company, 'purch');
  if not exists(select 1 from public.parties where id = p_party and company_id = p_company and kind = 'supplier') then raise exception 'اختر المورد' using errcode = '42501'; end if;
  with b as materialized (select x.id, x.no, x.date, x.due_date, x.total, x.currency, x.cost_center_id, row_number() over (order by x.date desc, x.created_at desc, x.id) rn from public.purchase_bills x
      where x.company_id = p_company and x.party_id = p_party and x.status = 'posted' and not x.is_opening
        and (p_company in (select public.unscoped_cos()) or (p_company, x.branch_id) in (select s_.company_id, s_.branch_id from public.scoped_branches() s_))),
  -- the last ten bills that have a line without an item
  a as materialized (select l.bill_id, l.account_code ac, l.vat_rate, l.vat_cat, l.input_use, dense_rank() over (order by b.rn) k from public.purchase_bill_lines l join b on b.id = l.bill_id where l.account_code is not null),
  a10 as materialized (select * from a where k <= 10),
  top as (select ac, count(distinct bill_id) used, (select count(distinct bill_id) from a10) n from a10 group by ac order by 2 desc, min(k), ac limit 1),
  pick as (select * from top where used >= 2 and used >= 0.6 * n),
  vr as (select a10.vat_rate r, count(distinct a10.bill_id) c, (select used from pick) n from a10 join pick using (ac) group by 1 order by 2 desc, min(a10.k) limit 1),
  vc as (select a10.vat_cat r, a10.input_use u, count(distinct a10.bill_id) c, (select used from pick) n from a10 join pick using (ac) group by 1, 2 order by 3 desc, min(a10.k) limit 1),
  b10 as (select * from b where rn <= 10),
  cc as (select cost_center_id id, count(*) used, (select count(*) from b10) n from b10 group by 1 order by 2 desc, min(rn) limit 1),
  du as (select due_date - date d, count(*) used, (select count(*) from b10) n from b10 group by 1 order by 2 desc, min(rn) limit 1),
  pd as (select count(*) n, percentile_cont(0.5) within group (order by z.d) d from (select max(p.date) - b10.date d from b10 join public.payments p on p.bill_id = b10.id where p.direction = 'out' group by b10.id, b10.date, b10.total having sum(p.amount) >= b10.total - 0.01) z),
  am as (select count(*) n, round(percentile_cont(0.5) within group (order by total)::numeric, 2) med from (select total from b where rn <= 12) z),
  it as (select distinct on (l.item_id) l.item_id, l.unit_price, l.fx_price, b.currency, b.date, b.no from public.purchase_bill_lines l join b on b.id = l.bill_id where l.item_id is not null order by l.item_id, b.rn, l.id desc)
  select jsonb_build_object('bills', (select count(*) from b),
    'account', (select jsonb_build_object('code', ac, 'used', used, 'of', n) from pick),
    'vat', (select jsonb_build_object('rate', r, 'used', c, 'of', n) from vr where c >= 2 and c >= 0.6 * n),
    'tax', (select jsonb_build_object('cat', r, 'use', u, 'used', c, 'of', n) from vc where c >= 2 and c >= 0.6 * n and (r is not null or u <> 't')),
    'cc', (select jsonb_build_object('id', c.id, 'name', c.name, 'used', cc.used, 'of', cc.n) from cc join public.cost_centers c on c.id = cc.id and c.active where cc.used >= 2 and cc.used >= 0.6 * cc.n),
    'due', (select jsonb_build_object('days', d, 'used', used, 'of', n) from du where used >= 2 and used >= 0.6 * n),
    'paid', (select jsonb_build_object('days', round(d::numeric), 'of', n) from pd where n >= 2),
    'usual', (select jsonb_build_object('median', med, 'of', n) from am where n >= 4),
    'items', coalesce((select jsonb_object_agg(z.item_id, jsonb_build_object('price', z.unit_price, 'fx', z.fx_price, 'cur', z.currency, 'on', z.date, 'no', z.no)) from (select * from it order by date desc limit 1000) z), '{}')) into o;
  return o;
end $$;
revoke all on function public.bill_hint(uuid, uuid) from public, anon;
grant execute on function public.bill_hint(uuid, uuid) to authenticated;

-- ---------- 2. the payroll helper ----------
-- what HR looked into: the finding as it stood (sig = its figures), the note, who and when. Reached through the functions below only
create table if not exists public.pay_help_marks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  run_id uuid not null references public.payroll_runs(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  code text not null, ref text not null default '', sig text not null, level text not null, amount numeric, facts jsonb not null default '{}',
  note text not null check (length(btrim(note)) between 3 and 500), by_user uuid, by_name text, at timestamptz not null default now(),
  unique (run_id, employee_id, code, ref));
create index if not exists pay_help_marks_co on public.pay_help_marks(company_id); create index if not exists pay_help_marks_emp on public.pay_help_marks(employee_id);
alter table public.pay_help_marks enable row level security; revoke all on public.pay_help_marks from public, anon, authenticated;
drop trigger if exists a0_ro_guard on public.pay_help_marks;
create trigger a0_ro_guard before insert or update or delete on public.pay_help_marks for each row execute function public.ro_guard();
drop trigger if exists audit_pay_help_marks on public.pay_help_marks;
create trigger audit_pay_help_marks after insert or update or delete on public.pay_help_marks for each row execute function public.audit_trigger();

-- an allowance's name without what is only spelling (the letters are written by their codes: alef forms, taa marbuta, the article): «بدل السكن», «سكن» and «السكن» are one
create or replace function public.pay_help_key(p text) returns text language sql immutable set search_path = public as $$
  select btrim(regexp_replace(regexp_replace(translate(lower(btrim(coalesce(p, ''))), E'\u0623\u0625\u0622\u0629\u0649', E'\u0627\u0627\u0627\u0647\u064a'), '(^|\s)(بدل|allowance)(\s|$)', ' ', 'g'), E'(^|\\s)\u0627\u0644', '\1', 'g')) $$;

-- one row for each finding. lvl: error = the payroll is wrong or money goes to the wrong place; check = somebody looks; info = said only.
-- The findings of payroll_check (0375, 0378) are taken from it as they are; the rest is read once for everybody, never person by person
create or replace function public.pay_help_rows(p_run uuid, p_lim boolean, p_pct numeric) returns table(emp uuid, lvl text, code text, ref text, amt numeric, facts jsonb)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare r public.payroll_runs; ms date; me date; pms date; pp record; x jsonb; c public.companies; td date := public.riyadh_today(); att_used boolean; pct numeric := least(greatest(coalesce(p_pct, 20), 1), 500);
begin
  select * into r from public.payroll_runs where id = p_run; if r.status is distinct from 'draft' then return; end if;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date; pms := (ms - interval '1 month')::date;
  select * into pp from public.payroll_period(r.company_id, r.year, r.month); select * into c from public.companies where id = r.company_id;
  x := public.payroll_check_data(p_run, p_lim);
  att_used := c.att_enabled and exists(select 1 from public.attendance a where a.company_id = r.company_id and a.day between pp.ps and least(pp.pe, me));
  return query
  with sc as materialized (select s_.employee_id e from public.scoped_emps() s_ where p_lim and s_.company_id = r.company_id),
  l as materialized (select l_.*, l_.gross + l_.arrears due, coalesce(l_.calc_at, r.prepared_at) c_at from public.payroll_lines l_ where l_.run_id = p_run and not l_.calc_pending and (not p_lim or l_.employee_id in (select sc.e from sc))),
  e as materialized (select e_.* from public.employees e_ where e_.company_id = r.company_id and (e_.end_date is null or e_.end_date >= pms or e_.id in (select l.employee_id from l))),
  -- his line of the month before, in whichever payroll it was
  p as materialized (select distinct on (x_.employee_id) x_.*, coalesce(x_.calc_at, y_.approved_at, y_.prepared_at) c_at from public.payroll_runs y_ join public.payroll_lines x_ on x_.run_id = y_.id
      where y_.company_id = r.company_id and make_date(y_.year, y_.month, 1) = pms and not x_.calc_pending order by x_.employee_id, x_.gross desc),
  -- the wage in force on his last day of this month, as wage_month reads it
  w as materialized (select l.employee_id e, coalesce(h.basic, e.basic) b, coalesce(h.housing, e.housing) hs from l join e on e.id = l.employee_id left join lateral (select s.basic, s.housing from public.salary_history s
      where s.employee_id = l.employee_id and s.wage_change and s.effective_on <= least(me, coalesce(e.end_date, me)) order by s.effective_on desc, s.created_at desc, s.id desc limit 1) h on true),
  -- wage changes this payroll is the first to pay
  hs as materialized (select s.employee_id e, s.prev_gross, s.gross, s.effective_on, s.created_at, nullif(btrim(s.reason), '') reason, s.id from public.salary_history s join l on l.employee_id = s.employee_id join p on p.employee_id = s.employee_id
      where s.company_id = r.company_id and s.wage_change and s.effective_on <= me and s.created_at > p.c_at and s.prev_gross is not null and s.prev_gross <> s.gross),
  -- ---- what payroll_check knows
  ch as materialized (select (z->>'emp')::uuid e, k.why from jsonb_array_elements(coalesce(x->'changed', '[]')) z, jsonb_array_elements_text(z->'why') k(why)),
  f_ch as (select ch.e, 'error' lv, case when ch.why = 'new' then 'missing' else 'after_end' end cd, '' rf, case when ch.why = 'new' then e.basic + e.housing + e.transport else l.net end am,
        case when ch.why = 'new' then jsonb_build_object('hire', e.hire_date) else jsonb_build_object('end', e.end_date) end fx from ch join e on e.id = ch.e left join l on l.employee_id = ch.e where ch.why = 'new' or (ch.why = 'end' and e.end_date < ms and l.employee_id is not null)
      union all
      -- more days paid than he was employed in the month (a month is 30 days, the last of them stands for the 31st, as in wage_month)
      select z.e, 'error', 'part_full', '', round(z.gross * (z.pd - z.al) / nullif(z.pd, 0), 2), jsonb_build_object('paid', z.pd, 'days', z.al, 'hire', z.hd, 'end', z.ed) from (select l.employee_id e, l.gross, l.paid_days pd, case when e.hire_date > ms then e.hire_date end hd, case when e.end_date between ms and me then e.end_date end ed,
            greatest(case when e.hire_date > me then 0 else 1 end, case when e.end_date between ms and me - 1 then least(30, extract(day from e.end_date)::int) else 30 end - case when e.hire_date > ms then extract(day from e.hire_date)::int else 1 end + 1) al
          from l join e on e.id = l.employee_id where (e.hire_date > ms or e.end_date between ms and me) and coalesce(e.end_date, me) >= ms) z where z.pd > z.al),
  f_ch2 as (select ch.e, 'error', 'changed', '', null::numeric, jsonb_build_object('why', jsonb_agg(distinct ch.why)) from ch where ch.why not in ('new', 'gap') and ch.e not in (select f_ch.e from f_ch) group by ch.e
      union all select ch.e, 'check', 'gap', '', null, '{}' from ch where ch.why = 'gap'),
  f_st as (select (z->>'emp')::uuid, 'error', case when i->>'why' = 'loan' then 'loan_over' else 'stale' end, (i->>'why') || ':' || coalesce(i->>'ref', ''), abs((i->>'amount')::numeric), jsonb_build_object('why', i->>'why', 'month', i->>'month', 'qty', i->'qty')
      from jsonb_array_elements(coalesce(x->'stale', '[]')) z, jsonb_array_elements(z->'items') i where not coalesce((i->>'said')::boolean, false)
    union all select (z->>'emp')::uuid, 'check', 'kept', '', (z->>'bonus')::numeric, jsonb_build_object('bonus', z->'bonus', 'ot', z->'ot', 'ded', z->'ded') from jsonb_array_elements(coalesce(x->'kept', '[]')) z
    union all select (z->>'emp')::uuid, 'check', 'basis', '', (z->>'amount')::numeric, jsonb_build_object('from', z->'from', 'to', z->'to', 'days', z->'days') from jsonb_array_elements(coalesce(x->'basis', '[]')) z
    union all select z.v::uuid, 'check', 'settle', '', null, '{}' from jsonb_array_elements_text(coalesce(x->'settle_miss', '[]')) z(v)),
  -- ---- the wage
  f_wg as (select distinct on (hs.e) hs.e, 'check', 'wage', 'reason', hs.gross - hs.prev_gross, jsonb_build_object('from', hs.prev_gross, 'to', hs.gross, 'on', hs.effective_on) from hs where hs.reason is null or hs.reason = 'تعديل من ملف الموظف' order by hs.e, hs.created_at desc, hs.id),
  f_wn as (select l.employee_id, 'error', 'wage', 'nolog', l.basic + l.housing + l.transport - p.basic - p.housing - p.transport, jsonb_build_object('from', p.basic + p.housing + p.transport, 'to', l.basic + l.housing + l.transport) from l join p on p.employee_id = l.employee_id
      where l.paid_days = 30 and p.paid_days = 30 and abs(l.basic + l.housing + l.transport - p.basic - p.housing - p.transport) > 0.05 and not exists(select 1 from public.salary_history s where s.employee_id = l.employee_id and s.wage_change and s.effective_on between pms + 1 and me)
        and not exists(select 1 from hs where hs.e = l.employee_id)),
  -- ---- the same account or the same identity for two people
  ib as materialized (select e.id, upper(regexp_replace(e.iban, '\s', '', 'g')) k from e where nullif(btrim(e.iban), '') is not null and (e.end_date is null or e.end_date >= ms or e.id in (select l.employee_id from l))),
  nd as materialized (select e.id, btrim(e.national_id) k from e where nullif(btrim(e.national_id), '') is not null and (e.end_date is null or e.end_date >= ms or e.id in (select l.employee_id from l))),
  du as materialized (select 'iban_dup' cd, k, array_agg(id order by id) ids from ib group by k having count(*) > 1 union all select 'id_dup', k, array_agg(id order by id) from nd group by k having count(*) > 1),
  f_du as (select l.employee_id, 'error', du.cd, '', case when du.cd = 'iban_dup' then l.net end, jsonb_build_object('last', right(du.k, 4), 'n', cardinality(du.ids) - 1, 'with', coalesce((select jsonb_agg(jsonb_build_object('no', o.emp_no, 'name', o.full_name) order by o.emp_no) from e o
        where o.id = any(du.ids) and o.id <> l.employee_id and (not p_lim or o.id in (select sc.e from sc))), '[]')) from du cross join lateral unnest(du.ids) m(id) join l on l.employee_id = m.id),
  f_ib as (select l.employee_id, case when i.k is null then 'check' else 'error' end, case when i.k is null then 'iban_none' else 'iban_bad' end, '', l.net, case when i.k is null then '{}' else jsonb_build_object('last', right(i.k, 4)) end
      from l left join ib i on i.id = l.employee_id where l.net > 0 and (i.k is null or not public.iban_valid(i.k))),
  -- ---- the net and the deductions. Art. 93: what is deducted stays within half the wage due (unpaid absence is wage not earned, and wage paid in advance is not a deduction: the same sum as payroll_line_recalc)
  d as materialized (select l.employee_id e, l.gosi + l.deductions + l.damages + l.penalty_fine + l.advance + l.carry_in ded, l.absence + l.att_absence + l.late_deduction + l.sick_deduction off_, l.leave_paid + l.housing_paid pre from l),
  f_nt as (select l.employee_id, case when l.net = 0 and l.carry_out = 0 and d.pre + d.off_ >= l.due - d.ded - 0.01 and (d.pre > 0 or l.absence > 0) then 'info' else 'error' end, 'net', '', l.net, jsonb_build_object('due', l.due + l.overtime + l.bonus, 'ded', d.ded, 'off', d.off_, 'pre', d.pre, 'carry', l.carry_out) from l join d on d.e = l.employee_id
      where l.net <= 0 and l.due + l.overtime + l.bonus > 0),
  f_hf as (select l.employee_id, 'error', 'half', '', round(d.ded - round(l.due * 0.5, 2), 2), jsonb_build_object('ded', d.ded, 'due', l.due, 'half', round(l.due * 0.5, 2)) from l join d on d.e = l.employee_id where d.ded > round(l.due * 0.5, 2) + 0.01),
  -- ---- overtime. Where attendance counts it, approved requests are already inside it: hours typed by hand have nothing behind them
  rq as materialized (select q.employee_id e, sum((q.payload->>'hours')::numeric) h from public.requests q where q.company_id = r.company_id and q.kind = 'overtime' and q.status = 'approved' and q.from_date between pp.ps and pp.pe group by 1),
  f_ot as (select l.employee_id, 'check', 'ot_typed', '', round(l.overtime * (l.overtime_hours - z.ok) / nullif(l.overtime_hours + l.att_ot_hours, 0), 2), jsonb_build_object('typed', l.overtime_hours, 'approved', z.ok, 'att', l.att_ot_hours)
      from l join e on e.id = l.employee_id left join rq on rq.e = l.employee_id cross join lateral (select case when c.att_enabled and not e.att_exempt then 0 else coalesce(rq.h, 0) end ok) z where l.overtime_hours > z.ok + 0.01),
  us as materialized (select x_.employee_id e, count(*) n, round(avg(x_.overtime_hours + x_.att_ot_hours), 1) h from public.payroll_runs y_ join public.payroll_lines x_ on x_.run_id = y_.id where y_.company_id = r.company_id and y_.status <> 'draft'
      and make_date(y_.year, y_.month, 1) >= ms - interval '6 months' and make_date(y_.year, y_.month, 1) < ms group by 1),
  f_oh as (select l.employee_id, 'check', 'ot_high', '', l.overtime, jsonb_build_object('hours', l.overtime_hours + l.att_ot_hours, 'usual', us.h, 'of', us.n) from l join us on us.e = l.employee_id
      where us.n >= 3 and l.overtime_hours + l.att_ot_hours >= us.h + 10 and l.overtime_hours + l.att_ot_hours >= us.h * 2),
  -- ---- a whole month without one punch, paid in full, where the others punch
  f_na as (select l.employee_id, 'error', 'no_att', '', l.net, jsonb_build_object('from', l.ot_from, 'to', l.att_through, 'shift', coalesce(e.shift_id, dp.shift_id) is not null or exists(select 1 from public.shifts s where s.company_id = r.company_id and s.is_default))
      from l join e on e.id = l.employee_id left join public.departments dp on dp.id = e.department_id where att_used and not e.att_exempt and c.att_start <= l.ot_from and l.att_through - l.ot_from >= 19 and l.gross > 0
        and l.absence + l.att_absence + l.sick_deduction = 0 and l.sick_days = 0 and l.absence_days = 0 and l.att_absent_days = 0
        and not exists(select 1 from public.attendance a where a.employee_id = l.employee_id and a.day between l.ot_from and l.att_through)
        and coalesce((select sum(least(q.to_date, l.att_through) - greatest(q.from_date, l.ot_from) + 1) from public.requests q where q.employee_id = l.employee_id and q.kind in ('leave', 'trip', 'remote') and q.status = 'approved' and q.from_date <= l.att_through and q.to_date >= l.ot_from), 0) * 2 < l.att_through - l.ot_from + 1),
  -- ---- papers that have expired for somebody being paid
  f_dc as (select pd.employee_id, 'check', 'paper', pd.label, null::numeric, jsonb_build_object('doc', pd.label, 'due', pd.due) from public.papers_due(r.company_id, 0) pd join l on l.employee_id = pd.employee_id where pd.due < td and l.gross > 0 and (pd.kind = 'contract' or pd.label in ('iqama', 'work_permit'))),
  -- ---- GOSI: the share the wage in force gives, by the same functions, against the share in the line. Arrears of the month before carry their own share: left to «changed»
  gz as materialized (select l.employee_id e, l.gosi, l.employer_gosi, round(public.gosi_emp_for(e.*, w.b, w.hs, g.nw, me) * l.paid_days / 30.0, 2) + coalesce(rt.a, 0) xe, round(public.gosi_er_for(e.*, w.b, w.hs, g.nw, me) * l.paid_days / 30.0, 2) + coalesce(rt.b, 0) xr, w.b + w.hs wg
      from l join public.employees e on e.id = l.employee_id join w on w.e = l.employee_id cross join lateral (select public.gosi_is_new(e.gosi_new, e.hire_date) nw) g
      left join (select i.employee_id, sum(i.gosi) a, sum(i.gosi_er) b from public.pay_retro_items i where i.settled_run = p_run group by 1) rt on rt.employee_id = l.employee_id where l.arrears_days = 0 and l.employee_id not in (select ch.e from ch)),
  f_gs as (select gz.e, 'error', 'gosi', '', gz.gosi - gz.xe, jsonb_build_object('line', gz.gosi, 'calc', gz.xe, 'er_line', gz.employer_gosi, 'er_calc', gz.xr, 'wage', gz.wg) from gz where abs(gz.gosi - gz.xe) > 0.05 or abs(gz.employer_gosi - gz.xr) > 0.05),
  -- ---- the same allowance twice, or an allowance that repeats the housing or transport of his file
  al as materialized (select a.id, a.employee_id e, a.name, a.amount, greatest(a.start_on, ms) s, least(coalesce(a.end_on, me), me) t, public.pay_help_key(a.name) k from public.employee_allowances a join l on l.employee_id = a.employee_id where a.start_on <= me and (a.end_on is null or a.end_on >= ms) and a.amount > 0),
  f_al as (select a.e, 'check', 'allow', a.k, least(a.amount, min(b.amount)), jsonb_build_object('name', a.name, 'amount', a.amount, 'twin', 'allow') from al a join al b on b.e = a.e and b.k = a.k and b.id > a.id and b.s <= a.t and a.s <= b.t and not exists(select 1 from al o where o.e = a.e and o.k = a.k and o.id < a.id) group by a.e, a.k, a.amount, a.name
      union all select al.e, 'check', 'allow', 'file:' || al.k, max(al.amount), jsonb_build_object('name', max(al.name), 'amount', max(al.amount), 'twin', case when al.k in ('سكن', 'housing') then 'housing' else 'transport' end) from al join e on e.id = al.e
        where (al.k in ('سكن', 'housing') and e.housing > 0) or (al.k in ('نقل', E'\u0645\u0648\u0627\u0635\u0644\u0627\u062a', 'transport', 'transportation') and e.transport > 0) group by al.e, al.k),
  -- ---- a loan's instalment that was due and is not here, or is smaller. When the limits of Art. 92 / 93 are the reason it is only said
  ln as materialized (select q.id, q.employee_id e, q.amount, round(q.amount / greatest(coalesce((q.payload->>'inst')::int, 1), 1), 2) inst, coalesce(sum(a.amount), 0) paid, coalesce(sum(a.amount) filter (where a.run_id = p_run), 0) here
      from public.requests q join l on l.employee_id = q.employee_id left join public.advance_deductions a on a.request_id = q.id where q.company_id = r.company_id and q.kind = 'advance' and q.status = 'approved' group by q.id, q.employee_id, q.amount, q.payload having q.amount > coalesce(sum(a.amount) filter (where a.run_id <> p_run), 0) + 0.004),
  l2 as (select ln.*, least(ln.inst, z.rest) want, z.rest from ln cross join lateral (select ln.amount - ln.paid + ln.here - public.settled_back('advance', ln.id) rest) z where ln.here < ln.inst - 0.01),
  l3 as (select l2.e, sum(l2.want) want, sum(l2.here) here, sum(l2.rest) rest from l2 where l2.rest > 0.004 and l2.here < l2.want - 0.01 group by 1),
  f_ln as (select l3.e, case when l.advance >= least(public.advance_cap(p_run, l3.e, l.due), greatest(0, round(l.due * 0.5, 2) - l.gosi - l.deductions - l.damages - l.penalty_fine)) - 0.01 then 'info' else 'check' end, 'loan', '', l3.want - l3.here, jsonb_build_object('want', l3.want, 'here', l3.here, 'rest', l3.rest)
      from l3 join l on l.employee_id = l3.e),
  -- ---- a raise with an earlier date whose difference was never worked out (payroll_ready asks the same, up to 300 people)
  rc as materialized (select l.employee_id e from l where exists(select 1 from public.salary_history h where h.employee_id = l.employee_id and h.wage_change and h.effective_on < ms and h.created_at > now() - interval '12 months' and h.reason is distinct from 'الأجر عند التعيين')
      or exists(select 1 from public.employee_allowances a where a.employee_id = l.employee_id and a.start_on < ms and a.created_at > now() - interval '12 months')),
  f_rt as (select rc.e, 'check', 'retro', '', null::numeric, '{}'::jsonb from rc where case when (select count(*) from rc) <= 300 then public.raise_unpaid(rc.e) else false end),
  f as materialized (select * from f_ch union all select * from f_ch2 union all select * from f_st union all select * from f_wg union all select * from f_wn union all select * from f_du union all select * from f_ib union all select * from f_nt union all select * from f_hf union all select * from f_ot
      union all select * from f_oh union all select * from f_na union all select * from f_dc union all select * from f_gs union all select * from f_al union all select * from f_ln union all select * from f_rt),
  -- ---- a net far from last month's that nothing above explains: absence, overtime, loans, fines and what was paid early have their own records and are set aside, and so is a bonus or a deduction of last month that is not repeated
  j as (select l.employee_id e, l.net now_, p.net was, l.gross - p.gross wage, l.bonus - p.bonus bonus, l.gosi - p.gosi gosi, l.deductions + l.damages - p.deductions - p.damages ded, l.allowances - p.allowances allow from l join p on p.employee_id = l.employee_id where l.paid_days = 30 and p.paid_days = 30 and p.net > 0 and l.net > 0),
  f_jm as (select j.e, 'check', 'jump', '', j.now_ - j.was, jsonb_build_object('was', j.was, 'now', j.now_, 'pct', round((j.now_ - j.was) / j.was * 100), 'wage', j.wage, 'allow', j.allow, 'bonus', j.bonus, 'gosi', j.gosi, 'ded', j.ded) from j
      where abs(j.now_ - j.was) > j.was * pct / 100 and abs(j.wage + greatest(j.bonus, 0) - j.gosi - greatest(j.ded, 0)) > j.was * pct / 100 and not exists(select 1 from hs where hs.e = j.e and hs.reason is not null)
        and not exists(select 1 from f where f.e = j.e and f.cd not in ('iban_none', 'iban_bad', 'iban_dup', 'id_dup', 'paper', 'loan')))
  select z.e, z.lv, z.cd, z.rf, round(z.am, 2), z.fx from (select * from f union all select * from f_jm) z where not p_lim or z.e in (select sc.e from sc);
end $$;
create or replace function public.pay_help_sig(p_code text, p_ref text, p_amt numeric, p_facts jsonb) returns text language sql immutable set search_path = public as $$
  select md5(concat_ws('|', p_code, p_ref, coalesce(round(p_amt, 2)::text, '-'), p_facts::text)) $$;
revoke all on function public.pay_help_key(text), public.pay_help_rows(uuid, boolean, numeric), public.pay_help_sig(text, text, numeric, jsonb) from public, anon, authenticated;

-- the whole answer: who reads a payroll reads it (payroll_check), people of other branches left out. An approved payroll shows what was confirmed on it
create or replace function public.pay_help(p_run uuid, p_pct numeric default 20) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs; lim boolean; rows jsonb; n int;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found or not coalesce(public.pay_read_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(r.company_id, array['pay']);
  lim := not (r.company_id in (select public.unscoped_cos()));
  select count(*) into n from public.payroll_lines l where l.run_id = p_run and (not lim or (r.company_id, l.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_));
  if lim and n = 0 then raise exception 'لا أحد من فروعك في هذا المسير' using errcode = '42501'; end if;   -- as payroll_ready
  if r.status = 'draft' then
    select coalesce(jsonb_agg(jsonb_build_object('emp', z.emp, 'no', e.emp_no, 'name', e.full_name, 'level', z.lvl, 'code', z.code, 'ref', z.ref, 'amount', z.amt, 'facts', z.facts, 'sig', z.sig,
        'mark', case when m.id is not null then jsonb_build_object('note', m.note, 'by', m.by_name, 'at', m.at) end, 'was', case when o.id is not null and m.id is null then jsonb_build_object('note', o.note, 'by', o.by_name, 'at', o.at) end)
        order by array_position(array['error', 'check', 'info'], z.lvl), z.code, e.emp_no, z.ref), '[]') into rows
      from (select h.*, public.pay_help_sig(h.code, h.ref, h.amt, h.facts) sig from public.pay_help_rows(p_run, lim, p_pct) h) z join public.employees e on e.id = z.emp
      left join public.pay_help_marks m on m.run_id = p_run and m.employee_id = z.emp and m.code = z.code and m.ref = z.ref and m.sig = z.sig
      left join public.pay_help_marks o on o.run_id = p_run and o.employee_id = z.emp and o.code = z.code and o.ref = z.ref;
  else
    select coalesce(jsonb_agg(jsonb_build_object('emp', m.employee_id, 'no', e.emp_no, 'name', e.full_name, 'level', m.level, 'code', m.code, 'ref', m.ref, 'amount', m.amount, 'facts', m.facts, 'sig', m.sig, 'mark', jsonb_build_object('note', m.note, 'by', m.by_name, 'at', m.at)) order by m.at, e.emp_no), '[]') into rows
      from public.pay_help_marks m join public.employees e on e.id = m.employee_id where m.run_id = p_run and (not lim or (r.company_id, m.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_));
  end if;
  return jsonb_build_object('run', jsonb_build_object('id', r.id, 'year', r.year, 'month', r.month, 'status', r.status), 'lines', n, 'limited', lim, 'rows', rows,
    'earlier', coalesce((select jsonb_agg(to_char(make_date(y.year, y.month, 1), 'YYYY-MM') order by y.year, y.month) from public.payroll_runs y where r.status = 'draft' and y.company_id = r.company_id and y.status = 'draft' and y.group_id is not distinct from r.group_id
       and make_date(y.year, y.month, 1) < make_date(r.year, r.month, 1) and exists(select 1 from public.payroll_lines l where l.run_id = y.id)), '[]'));
end $$;

-- «checked»: one note for one finding or for many. p_items = [{emp, code, ref, sig}], as pay_help gave them; figures that moved since are refused.
-- What payroll_stale_stop refuses has its own way out (payroll_line_accept) and can not be marked here. p_undo takes the mark off
create or replace function public.pay_help_mark(p_run uuid, p_items jsonb, p_note text, p_undo boolean default false, p_pct numeric default 20) returns integer language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; n int; k int; lim boolean; i record;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found or not coalesce(public.pay_prep_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(r.company_id, array['pay']);
  lim := not (r.company_id in (select public.unscoped_cos()));
  if lim and not exists(select 1 from public.payroll_lines l join public.scoped_emps() s_ on s_.company_id = r.company_id and s_.employee_id = l.employee_id where l.run_id = p_run) then raise exception 'لا أحد من فروعك في هذا المسير' using errcode = '42501'; end if;
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' then raise exception 'اختيار غير صحيح'; end if;
  n := jsonb_array_length(p_items); if n not between 1 and 5000 then raise exception 'اختيار غير صحيح'; end if;
  if not coalesce(p_undo, false) and length(btrim(coalesce(p_note, ''))) not between 3 and 500 then raise exception 'اكتب ما تأكدت منه (3 أحرف على الأقل)'; end if;
  perform public.emps_scope_need(array(select distinct (z->>'emp')::uuid from jsonb_array_elements(p_items) z));   -- nobody of another branch
  for i in select distinct (z->>'emp')::uuid e from jsonb_array_elements(p_items) z loop perform public.not_own_pay(r.company_id, i.e); end loop;
  if not coalesce(p_undo, false) and exists(select 1 from jsonb_array_elements(p_items) z where z->>'code' in ('stale', 'loan_over')) then raise exception 'ما حُسب مرتين لا يكفي تأكيده: أعد احتساب المسير، أو اكتب سبب اعتماد البند من صفحة المسير'; end if;
  if coalesce(p_undo, false) then
    delete from public.pay_help_marks m using jsonb_array_elements(p_items) z where m.run_id = p_run and m.employee_id = (z->>'emp')::uuid and m.code = z->>'code' and m.ref = coalesce(z->>'ref', '')
       and (not lim or (r.company_id, m.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_));
    get diagnostics k = row_count; return k;
  end if;
  insert into public.pay_help_marks(company_id, run_id, employee_id, code, ref, sig, level, amount, facts, note, by_user, by_name)
  select r.company_id, p_run, h.emp, h.code, h.ref, public.pay_help_sig(h.code, h.ref, h.amt, h.facts), h.lvl, h.amt, h.facts, btrim(p_note), (select auth.uid()), public.signer_name(r.company_id)
    from public.pay_help_rows(p_run, lim, p_pct) h join (select distinct (z->>'emp')::uuid e, z->>'code' c, coalesce(z->>'ref', '') f, z->>'sig' s from jsonb_array_elements(p_items) z) q
      on q.e = h.emp and q.c = h.code and q.f = h.ref and q.s = public.pay_help_sig(h.code, h.ref, h.amt, h.facts)
  on conflict (run_id, employee_id, code, ref) do update set sig = excluded.sig, level = excluded.level, amount = excluded.amount, facts = excluded.facts, note = excluded.note, by_user = excluded.by_user, by_name = excluded.by_name, at = now();
  get diagnostics k = row_count;
  if k <> (select count(distinct (z->>'emp', z->>'code', coalesce(z->>'ref', ''))) from jsonb_array_elements(p_items) z) then raise exception 'تغيرت الأرقام بعد فتح الصفحة: حدّثها ثم أكد من جديد'; end if;
  return k;
end $$;
revoke all on function public.pay_help(uuid, numeric), public.pay_help_mark(uuid, jsonb, text, boolean, numeric) from public, anon;
grant execute on function public.pay_help(uuid, numeric), public.pay_help_mark(uuid, jsonb, text, boolean, numeric) to authenticated;
