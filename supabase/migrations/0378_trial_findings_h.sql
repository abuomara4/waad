-- 0378: third round of the 500-person trial company (findings H, 2026-12-26). Payrolls of two months open at once, and what is entered after a draft was prepared.
--   a line says when it was worked out; a day, a fine, an earlier unpaid day or a shortfall is taken by one payroll only, whichever month is approved first
--   a line made of days that another approved payroll has counted is refused at the signature and at the approval, until it is recalculated; nothing is changed by itself
--   a fine taken by a payroll already marked paid was taken again by the next one (since 0029): it counts now
--   what was counted twice in approved months, and fines cancelled before 0375, are listed for HR on #/retro; nothing is given back by itself
-- Functions are patched on their present bodies; a patch that does not find its text stops the migration. No patch is anchored on a comment.
create or replace function pg_temp.p78(p_fn text, p_old text, p_new text, p_n int default 1) returns void language plpgsql as $$
declare d text; o oid;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;                              -- applied before
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> p_n then raise exception '0378: % does not hold (% times): %', p_fn, p_n, left(p_old, 140); end if;
  execute replace(d, p_old, p_new);
end $$;

/* ================= 1. each amount once, whichever month is approved first (H1) ================= */
alter table public.payroll_lines add column if not exists calc_at timestamptz;      -- when the line was last worked out (older drafts: the run's prepared_at)

-- the last day approved payrolls had counted for him before a given month, as known at a given moment
create or replace function public.pay_counted_to(p_emp uuid, p_before date, p_asof timestamptz default null) returns date language sql stable security definer set search_path = public as $$
  select max(coalesce(x.att_through, least(coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date), (r.approved_at at time zone 'Asia/Riyadh')::date)))
    from public.payroll_lines x join public.payroll_runs r on r.id = x.run_id where x.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) < p_before and (p_asof is null or r.approved_at <= p_asof) $$;
-- from which day a line counted attendance. Lines from before 0375 did not keep it: the start as it was when the draft was prepared is taken when the
-- line's own minutes (or its days of absence) are those of the longer stretch and not of the shorter one
create or replace function public.pay_line_from(p_run uuid, p_emp uuid) returns date language plpgsql stable security definer set search_path = public as $$
declare l public.payroll_lines; r public.payroll_runs; ms date; af date; nar date; wid date; t date; w record; n record; c1 int; c2 int;
begin
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp; if l.ot_from is not null then return l.ot_from; end if;
  select * into r from public.payroll_runs where id = p_run; ms := make_date(r.year, r.month, 1); af := coalesce(r.att_from, ms);
  nar := least(af, coalesce(public.pay_counted_to(p_emp, ms) + 1, af)); wid := least(af, coalesce(public.pay_counted_to(p_emp, ms, coalesce(l.calc_at, r.prepared_at, r.approved_at)) + 1, af));
  if wid >= nar then return nar; end if;
  t := coalesce(l.att_through, least(coalesce(r.att_to, (ms + interval '1 month - 1 day')::date), (r.approved_at at time zone 'Asia/Riyadh')::date - 1));
  if r.status = 'draft' then return wid; end if;
  select coalesce(sum(a.late_min), 0) lt, round(coalesce(sum(a.ot_min), 0) / 60.0, 2) ot into w from public.attendance a where a.employee_id = p_emp and a.day between wid and t;
  select coalesce(sum(a.late_min), 0) lt, round(coalesce(sum(a.ot_min), 0) / 60.0, 2) ot into n from public.attendance a where a.employee_id = p_emp and a.day between nar and t;
  if (w.lt, w.ot) is distinct from (n.lt, n.ot) then return case when l.late_min = w.lt and l.att_ot_hours = w.ot then wid else nar end; end if;
  select count(*) into c1 from public.att_month_days(p_emp, wid, t); select count(*) into c2 from public.att_month_days(p_emp, nar, t);
  return case when c1 <> c2 and l.att_absent_days = c1 then wid else nar end;
end $$;
-- unpaid and sick days of earlier closed months that no payroll has taken, also not a later month approved before this one
create or replace function public.pay_later(p_emp uuid, p_ms date) returns table(att_from date, unpaid numeric, sick_days numeric, sick numeric) language sql stable security definer set search_path = public as $$
  select min(public.pay_line_from(r.id, p_emp)) filter (where l.att_through is null or l.ot_from is null or l.ot_from <= l.att_through), coalesce(sum(l.absence_prev_days), 0), coalesce(sum(l.sick_prev_days), 0), coalesce(sum(l.sick_prev), 0)
    from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) > p_ms $$;
revoke all on function public.pay_counted_to(uuid, date, timestamptz), public.pay_line_from(uuid, uuid), public.pay_later(uuid, date) from public, anon, authenticated;

select pg_temp.p78('payroll_line_recalc', $a$prev numeric := 0; ab_amt numeric;$a$, $n$pl record; prev numeric := 0; ab_amt numeric;$n$);
select pg_temp.p78('payroll_line_recalc', $a$  vae := least(vpe, public.riyadh_today() - 1);$a$, $n$  vae := least(vpe, public.riyadh_today() - 1);
  -- 0378: a later month approved first has counted these days already; nothing left = an empty stretch (from the day after its end)
  select * into pl from public.pay_later(p_emp, ms);
  if pl.att_from <= vas then vas := vae + 1; elsif pl.att_from <= vae then vae := pl.att_from - 1; end if;$n$);
select pg_temp.p78('payroll_line_recalc', $a$  prev := public.unpaid_leave_undeducted(p_emp, ms);$a$, $n$  prev := greatest(0, public.unpaid_leave_undeducted(p_emp, ms) - pl.unpaid);$n$);
select pg_temp.p78('payroll_line_recalc', $a$  select * into sp from public.sick_undeducted(p_emp, ms);$a$, $n$  select greatest(0, s_.days - pl.sick_days) days, greatest(0, s_.amount - pl.sick) amount into sp from public.sick_undeducted(p_emp, ms) s_;$n$);
select pg_temp.p78('payroll_line_recalc', $a$ot_from = vas, day_hours = v_h,$a$, $n$ot_from = vas, calc_at = clock_timestamp(), day_hours = v_h,$n$);
-- since 0029 only payrolls approved and not yet marked paid were counted: a fine was taken again after the wages were marked paid
select pg_temp.p78('payroll_line_recalc', $a$where x.penalty_id = p.id and rr.status = 'approved'), 0) due$a$, $n$where x.penalty_id = p.id and rr.status <> 'draft'), 0) due$n$);
select pg_temp.p78('payroll_carry_due', $a$where w.employee_id = p_emp), 0) - public.settled_back('carry', p_emp))$a$, $n$where w.employee_id = p_emp), 0) - public.settled_back('carry', p_emp)
    - coalesce((select sum(l.carry_in) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) >= p_before), 0))$n$);
-- a closed line closes every day it counted, also those before its own month
select pg_temp.p78('att_day_locked', $a$p_day between coalesce(r.att_from, make_date(r.year, r.month, 1))$a$, $n$p_day between least(coalesce(r.att_from, make_date(r.year, r.month, 1)), l.ot_from)$n$);

-- the people of a draft whose line is made of something an approved payroll has taken since: attendance days, fines, earlier unpaid or sick days, wage or housing
-- paid in advance, a shortfall. Set by set: it is asked at every signature
create or replace function public.payroll_stale_rows(p_run uuid) returns table(employee_id uuid, why text) language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs; ms date; pp record;
begin
  select * into r from public.payroll_runs where id = p_run; if r.status is distinct from 'draft' then return; end if;
  ms := make_date(r.year, r.month, 1); select * into pp from public.payroll_period(r.company_id, r.year, r.month);
  return query
  with l as materialized (select x.*, coalesce(x.calc_at, r.prepared_at) c_at from public.payroll_lines x where x.run_id = p_run),
  o as materialized (select x.employee_id e, make_date(o_.year, o_.month, 1) m, o_.approved_at ap, x.carry_in, x.absence_prev_days up, x.sick_prev sp, coalesce(x.ot_from, o_.att_from, make_date(o_.year, o_.month, 1)) f, x.ot_from is not null and x.ot_from > x.att_through nil,
      coalesce(x.att_through, least(coalesce(o_.att_to, (make_date(o_.year, o_.month, 1) + interval '1 month - 1 day')::date), (o_.approved_at at time zone 'Asia/Riyadh')::date)) t
      from public.payroll_runs o_ join public.payroll_lines x on x.run_id = o_.id where o_.company_id = r.company_id and o_.status <> 'draft'),
  n as (select l.employee_id e, coalesce(l.ot_from, least(pp.ps, (select max(o.t) + 1 from o where o.e = l.employee_id and o.m < ms and o.ap <= l.c_at))) f, l.att_through t from l where l.att_ot_hours + l.late_min + l.att_absent_days > 0)
  select n.e, 'att' from n where exists(select 1 from o where o.e = n.e and not o.nil and o.f <= n.t and o.t >= n.f)
  union all
  select distinct p.employee_id, 'fine' from public.penalty_deductions d join public.penalties p on p.id = d.penalty_id where d.run_id = p_run
     and d.amount + (select coalesce(sum(z.amount), 0) from public.penalty_deductions z join public.payroll_runs y on y.id = z.run_id where z.penalty_id = p.id and y.status <> 'draft') > p.fine + 0.004
  union all
  select a.employee_id, 'adv' from public.leave_advance_takes k join public.leave_advances a on a.id = k.advance_id where k.run_id = p_run and k.amount > a.amount - public.leave_advance_taken(a.id) + 0.004
  union all
  select a.employee_id, 'adv' from public.housing_adv_takes k join public.housing_advances a on a.id = k.advance_id where k.run_id = p_run and k.amount > a.amount - public.housing_adv_taken(a.id) + 0.004
  union all
  select l.employee_id, 'prev' from l where l.absence_prev_days > 0 and l.absence_prev_days > public.unpaid_leave_undeducted(l.employee_id, ms) - (select coalesce(sum(o.up), 0) from o where o.e = l.employee_id and o.m > ms) + 0.004
  union all
  select l.employee_id, 'prev' from l where l.sick_prev > 0 and l.sick_prev > (select s_.amount from public.sick_undeducted(l.employee_id, ms) s_) - (select coalesce(sum(o.sp), 0) from o where o.e = l.employee_id and o.m > ms) + 0.004
  union all
  select l.employee_id, 'carry' from l where l.carry_in > 0 and l.carry_in > public.payroll_carry_due(l.employee_id, ms) + 0.004;
end $$;

/* ================= 2. entered after the draft was prepared (H2): said, with a recalculation ================= */
-- end / hire: his first or last day; wage: a raise or an allowance; leave: unpaid or sick leave, or leave over a day counted as absence; att: overtime, lateness or
-- a punch corrected on a day the line has counted; prev: days of the month before that are due now; new: he belongs in this payroll and is not in it
create or replace function public.payroll_changed_rows(p_run uuid) returns table(employee_id uuid, why text) language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs; ms date; me date; pe date; vps date; vpe date; pms date; many boolean;
begin
  select * into r from public.payroll_runs where id = p_run; if r.status is distinct from 'draft' then return; end if;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date; pms := (ms - interval '1 month')::date;
  select z.ps, least(z.pe, me) into vps, pe from public.payroll_period(r.company_id, r.year, r.month) z; vpe := pe;
  -- a raise for hundreds at once: everybody it reaches is named without working out each wage first
  select count(distinct s.employee_id) > 500 into many from public.salary_history s join public.payroll_lines x on x.run_id = p_run and x.employee_id = s.employee_id where s.company_id = r.company_id and s.wage_change and s.created_at > coalesce(x.calc_at, r.prepared_at) and s.effective_on <= me;
  return query
  with l as materialized (select x.employee_id, x.paid_days, x.gross, x.absence_days, x.arrears_days, x.ot_from, x.att_through, x.late_min, x.att_ot_hours, x.att_absent_days, coalesce(x.calc_at, r.prepared_at) c_at,
      e.hire_date h, e.end_date z, e.pay_basis pb, e.pay_group_id g from public.payroll_lines x join public.employees e on e.id = x.employee_id where x.run_id = p_run and not x.calc_pending),
  w as (select l.*, exists(select 1 from public.salary_history s where s.employee_id = l.employee_id and s.wage_change and s.created_at > l.c_at and s.effective_on <= me)
                 or exists(select 1 from public.employee_allowances a where a.employee_id = l.employee_id and a.created_at > l.c_at and a.start_on <= me) raised from l),
  d as (select w.*, k.days kd, k.basic + k.housing + k.transport + k.allowances kg from w cross join lateral public.wage_month(w.employee_id, ms, me) k where (w.raised and not many) or w.h > ms or w.z between ms and me or w.paid_days <> 30),
  a as (select l.employee_id e, coalesce(sum(t.late_min), 0) lt, round(coalesce(sum(t.ot_min), 0) / 60.0, 2) ot, bool_or(t.updated_at > l.c_at) nw from l join public.attendance t on t.employee_id = l.employee_id and t.day between l.ot_from and l.att_through
         where l.ot_from is not null group by 1),
  u as (select q.employee_id e, sum(greatest(0, least(q.to_date, case when l.z between ms and me then least(me, l.z) else vpe end) - greatest(q.from_date, vps, l.h) + 1)) n from l join public.requests q on q.employee_id = l.employee_id
         where q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved' and q.from_date <= me and q.to_date >= vps group by 1)
  select l.employee_id, case when l.h > pe then 'hire' else 'end' end from l where l.h > pe or l.z < ms
  union all
  select d.employee_id, case when d.kd is distinct from d.paid_days then case when d.h > ms then case when d.z between ms and me then 'end' else 'hire' end else 'end' end else 'wage' end from d where not (d.h > pe or coalesce(d.z < ms, false)) and (d.kd is distinct from d.paid_days or d.kg is distinct from d.gross)
  union all
  select w.employee_id, 'wage' from w where many and w.raised and not (w.h > pe or coalesce(w.z < ms, false))
  union all
  select l.employee_id, 'leave' from l left join u on u.e = l.employee_id where coalesce(u.n, 0) <> l.absence_days
  union all
  select distinct l.employee_id, 'leave' from l join public.requests q on q.employee_id = l.employee_id where q.kind = 'leave' and q.status = 'approved' and q.sub is distinct from 'unpaid' and q.decided_at > l.c_at and q.from_date <= least(me, coalesce(l.att_through, me))
     and q.to_date >= coalesce(l.ot_from, vps) and (q.sub = 'sick' or l.att_absent_days > 0)
  union all
  select a.e, 'att' from a join l on l.employee_id = a.e where a.lt <> l.late_min or a.ot <> l.att_ot_hours or (a.nw and l.att_absent_days > 0)
  union all
  select l.employee_id, 'prev' from l cross join lateral public.prev_days_due(l.employee_id, ms, false) k where l.h between pms and ms - 1 and l.arrears_days <> k.days
  union all
  select e.id, 'new' from public.employees e where e.company_id = r.company_id and e.hire_date <= pe and (e.end_date is null or e.end_date >= ms) and e.pay_basis = 'monthly' and e.pay_group_id is not distinct from r.group_id
     and not exists(select 1 from public.payroll_lines x join public.payroll_runs y on y.id = x.run_id where x.employee_id = e.id and y.company_id = r.company_id and y.year = r.year and y.month = r.month) and not public.fs_covers(e.id, ms);
end $$;
revoke all on function public.payroll_stale_rows(uuid), public.payroll_changed_rows(uuid) from public, anon, authenticated;

-- told with the payroll and asked again at the moment of approval
select pg_temp.p78('payroll_check_data', $a$return '{"settle_miss": [], "kept": []}'; end if;$a$, $n$return '{"settle_miss": [], "kept": [], "stale": [], "changed": []}'; end if;$n$);
select pg_temp.p78('payroll_check_data', $a$  return jsonb_build_object('settle_miss',$a$, $n$  return jsonb_build_object('stale', coalesce((select jsonb_agg(jsonb_build_object('emp', z.employee_id, 'why', z.w)) from (select s.employee_id, jsonb_agg(distinct s.why) w from public.payroll_stale_rows(p_run) s
        where not p_lim or (r.company_id, s.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_) group by 1) z), '[]'),
    'changed', coalesce((select jsonb_agg(jsonb_build_object('emp', z.employee_id, 'why', z.w)) from (select s.employee_id, jsonb_agg(distinct s.why) w from public.payroll_changed_rows(p_run) s
        where not p_lim or (r.company_id, s.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_) group by 1) z), '[]')) || jsonb_build_object('settle_miss',$n$);
-- refused at the signatures and at the approval, by whichever screen or call
create or replace function public.payroll_stale_stop(p_run uuid) returns void language plpgsql stable security definer set search_path = public as $$
declare n int;
begin
  select count(distinct s.employee_id) into n from public.payroll_stale_rows(p_run) s;
  if n > 0 then raise exception 'في المسير % من الموظفين حُسبت لهم أيام أو حسميات دخلت في مسير معتمد آخر: اضغط «إعادة الاحتساب» ثم اعتمده', n using errcode = '55000'; end if;
end $$;
revoke all on function public.payroll_stale_stop(uuid) from public, anon, authenticated;
select pg_temp.p78('payroll_approve', $a$  if t.c = 0 then raise exception 'المسير فارغ'; end if;$a$, $n$  if t.c = 0 then raise exception 'المسير فارغ'; end if;
  perform public.payroll_stale_stop(p_run);   -- 0378$n$);
select pg_temp.p78('payroll_sign', $a$then raise exception 'المسير فارغ'; end if;$a$, $n$then raise exception 'المسير فارغ'; end if;
  perform public.payroll_stale_stop(p_run);   -- 0378$n$);
-- recalculation of the people named, 400 at a time; what was typed in their lines stays. Whoever does not belong in the payroll any more leaves it
create or replace function public.payroll_refresh(p_run uuid, p_emps uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; x uuid; n int := 0; ms date; pe date;
begin
  perform public.emps_scope_need(p_emps); select * into r from public.payroll_runs where id = p_run for update;
  if r.id is null or not (coalesce(public.has_role(r.company_id, array['hr','admin','owner']), false) or coalesce(public.fin_can(r.company_id, 'hr_pay_prep'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(r.company_id, array['pay']);
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  if coalesce(cardinality(p_emps), 0) not between 1 and 400 then raise exception 'اختيار غير صحيح'; end if;
  ms := make_date(r.year, r.month, 1); select least(z.pe, (ms + interval '1 month - 1 day')::date) into pe from public.payroll_period(r.company_id, r.year, r.month) z;
  for x in select l.employee_id from public.payroll_lines l where l.run_id = p_run and l.employee_id = any(p_emps) order by 1 loop
    if exists(select 1 from public.employees e where e.id = x and (e.hire_date > pe or e.end_date < ms or e.pay_basis <> 'monthly' or e.pay_group_id is distinct from r.group_id or public.fs_covers(e.id, ms))) then
      delete from public.payroll_lines where run_id = p_run and employee_id = x;
    else perform public.payroll_line_recalc(p_run, x); end if;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.payroll_refresh(uuid, uuid[]) from public, anon; grant execute on function public.payroll_refresh(uuid, uuid[]) to authenticated;

/* ================= 3. what approved payrolls counted twice, for HR to look at (H1). Reads only ================= */
-- one row for each person, month and kind. ot = paid to him twice; the others = taken from him twice. The month is that of the payroll approved later
create or replace function public.payroll_twice(p_company uuid, p_months int default 24) returns table(employee_id uuid, year int, month int, kind text, qty numeric, amount numeric) language plpgsql stable security definer set search_path = public as $$
declare since date;
begin
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(p_company, array['pay']);
  since := (date_trunc('month', public.riyadh_today()) - make_interval(months => greatest(1, least(coalesce(p_months, 24), 60))))::date;
  return query
  with r as materialized (select z.id, z.year y, z.month m, z.approved_at ap, make_date(z.year, z.month, 1) ms, z.att_from, z.att_to, z.prepared_at from public.payroll_runs z where z.company_id = p_company and z.status <> 'draft' and make_date(z.year, z.month, 1) >= since),
  l0 as materialized (select l.*, r.y, r.m, r.ms, r.ap, r.att_from raf, r.prepared_at pa, coalesce(l.att_through, least(coalesce(r.att_to, (r.ms + interval '1 month - 1 day')::date), (r.ap at time zone 'Asia/Riyadh')::date - 1)) t
      from r join public.payroll_lines l on l.run_id = r.id where p_company in (select public.unscoped_cos()) or (p_company, l.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)),
  -- lines from before 0375 keep no first day: it is worked out only where another month was approved after this one was prepared
  l as materialized (select l0.*, coalesce(l0.ot_from, case when exists(select 1 from r where r.ms < l0.ms and (l0.pa is null or r.ap > l0.pa)) then public.pay_line_from(l0.run_id, l0.employee_id) else coalesce(l0.raf, l0.ms) end) f from l0),
  pr as materialized (select b.employee_id e, b.run_id br, greatest(a.f, b.f) af, least(a.t, b.t) atx from l b join l a on a.employee_id = b.employee_id and a.run_id <> b.run_id and a.ap < b.ap and a.f <= b.t and a.t >= b.f and a.f <= a.t and b.f <= b.t),
  dd as (select br, e, sum(ot_min) ot, sum(late_min) lt from (select distinct pr.br, pr.e, t.day, t.ot_min, t.late_min from pr join public.attendance t on t.employee_id = pr.e and t.day between pr.af and pr.atx where t.ot_min + t.late_min > 0) z group by 1, 2),
  da as (select dd.*, (select sum(t.ot_min) from public.attendance t where t.employee_id = dd.e and t.day between b.f and b.t) ota, (select sum(t.late_min) from public.attendance t where t.employee_id = dd.e and t.day between b.f and b.t) lta from dd join l b on b.run_id = dd.br and b.employee_id = dd.e),
  tk as materialized (select k.run_id, k.employee_id e, k.kind kn, k.day, k.part - k.refunded_part p, k.amount - k.refunded am, k.weight w, l0.y, l0.m, l0.ap from public.payroll_takes k join l0 on l0.run_id = k.run_id and l0.employee_id = k.employee_id where k.company_id = p_company),
  out_ as (
    select b.employee_id e, b.y, b.m, 'ot' k, round(da.ot / 60.0, 2) q, round(b.overtime * b.att_ot_hours / nullif(b.att_ot_hours + b.overtime_hours, 0) * (da.ot::numeric / da.ota), 2) am from da join l b on b.run_id = da.br and b.employee_id = da.e where da.ot > 0 and b.overtime > 0
    union all select b.employee_id, b.y, b.m, 'late', da.lt, round(b.late_deduction * (da.lt::numeric / da.lta), 2) from da join l b on b.run_id = da.br and b.employee_id = da.e where da.lt > 0 and b.late_deduction > 0
    union all select x.e, x.y, x.m, 'absent', sum(x.p), sum(x.am) from tk x where x.kn = 'absent' and x.p > 0 and exists(select 1 from pr where pr.e = x.e and pr.br = x.run_id and x.day between pr.af and pr.atx) group by 1, 2, 3
    -- a line whose days of absence could not be told one by one (0370)
    union all select b.employee_id, b.y, b.m, 'absent', g.n, round(b.att_absence * least(1, g.n / b.att_absent_days), 2) from l b cross join lateral (select count(*)::numeric n from public.att_month_days(b.employee_id, b.f, b.t) d_ where exists(select 1 from pr where pr.e = b.employee_id and pr.br = b.run_id and d_ between pr.af and pr.atx)) g
       where b.att_absence > 0 and b.att_absent_days > 0 and g.n > 0 and exists(select 1 from pr where pr.e = b.employee_id and pr.br = b.run_id) and not exists(select 1 from tk where tk.run_id = b.run_id and tk.e = b.employee_id and tk.kn = 'absent')
    union all select z.e, z.y, z.m, z.kn, sum(z.ov), sum(round(z.am * z.ov / z.p, 2)) from (select x.*, least(x.p, greatest(0, sum(x.p) over (partition by x.e, x.kn, x.day order by x.ap, x.run_id) - 1)) ov from tk x where x.kn = 'unpaid' and x.p > 0) z where z.ov > 0.001 group by 1, 2, 3, 4
    -- a sick day may be taken in two parts (its wage ran out): more than its own weight is twice
    union all select z.e, z.y, z.m, 'sick', count(*)::numeric, sum(round(z.am * z.ov / z.w, 2)) from (select x.*, least(x.w, greatest(0, sum(x.w) over (partition by x.e, x.day order by x.ap, x.run_id) - (select max(s.w) from public.sick_days_w(x.e) s where s.day = x.day))) ov from tk x
         where x.kn = 'sick' and x.p > 0 and x.w > 0 and exists(select 1 from tk o where o.e = x.e and o.kn = 'sick' and o.day = x.day and o.run_id <> x.run_id and o.p > 0)) z where z.ov > 0.001 group by 1, 2, 3
    -- days of earlier months taken by two payrolls whose record could not say which days (0370)
    union all select b.employee_id, b.y, b.m, g.kind, least(p.d, p.o), round(g.amount * least(1, least(p.d, p.o) / nullif(g.days, 0)), 2) from l0 b join public.payroll_takes_gaps g on g.run_id = b.run_id and g.employee_id = b.employee_id and g.kind in ('unpaid', 'sick') and g.done_at is null
         cross join lateral (select case g.kind when 'unpaid' then b.absence_prev_days else b.sick_prev_days end d, (select coalesce(sum(case g.kind when 'unpaid' then o.absence_prev_days else o.sick_prev_days end), 0) from l0 o where o.employee_id = b.employee_id and o.run_id <> b.run_id and o.ap < b.ap) o) p where least(p.d, p.o) > 0
    union all select z.e, z.y, z.m, 'fine', null, sum(z.ov) from (select p.employee_id e, l0.y, l0.m, least(d.amount, greatest(0, sum(d.amount) over (partition by p.id order by l0.ap, l0.run_id) - p.fine)) ov from public.penalties p join public.penalty_deductions d on d.penalty_id = p.id
         join l0 on l0.run_id = d.run_id and l0.employee_id = p.employee_id where p.company_id = p_company and p.status = 'applied') z where z.ov > 0.004 group by 1, 2, 3
    union all select z.e, z.y, z.m, 'adv', null, sum(z.ov) from (select a.employee_id e, l0.y, l0.m, least(d.amount, greatest(0, sum(d.amount) over (partition by a.id order by l0.ap, l0.run_id) - a.amount)) ov from public.leave_advances a join public.leave_advance_takes d on d.advance_id = a.id
         join l0 on l0.run_id = d.run_id and l0.employee_id = a.employee_id where a.company_id = p_company
         union all select a.employee_id, l0.y, l0.m, least(d.amount, greatest(0, sum(d.amount) over (partition by a.id order by l0.ap, l0.run_id) - a.amount)) from public.housing_advances a join public.housing_adv_takes d on d.advance_id = a.id
         join l0 on l0.run_id = d.run_id and l0.employee_id = a.employee_id where a.company_id = p_company) z where z.ov > 0.004 group by 1, 2, 3
    union all select z.e, z.y, z.m, 'carry', null, z.ov from (select l0.employee_id e, l0.y, l0.m, least(l0.carry_in, greatest(0, sum(l0.carry_in) over (partition by l0.employee_id order by l0.ap, l0.run_id) - (select coalesce(sum(c.carry_out), 0) from public.payroll_lines c join public.payroll_runs cr on cr.id = c.run_id where c.employee_id = l0.employee_id and cr.status <> 'draft'))) ov
         from l0 where l0.carry_in > 0) z where z.ov > 0.004)
  select o.e, o.y, o.m, o.k, sum(o.q), sum(o.am) from out_ o where o.am > 0.004 group by 1, 2, 3, 4 order by 2, 3, 1, 4;
end $$;
revoke all on function public.payroll_twice(uuid, int) from public, anon; grant execute on function public.payroll_twice(uuid, int) to authenticated;

/* ================= 4. fines cancelled before 0375 that were never given back (E9). HR decides, one by one ================= */
create or replace function public.fines_unreturned(p_company uuid) returns table(employee_id uuid, run_id uuid, year int, month int, amount numeric) language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(p_company, array['pay']);
  return query
  select z.e, z.r, z.y, z.m, z.a - z.b from (
    select p.employee_id e, r.id r, r.year y, r.month m, sum(d.amount) a, coalesce((select sum(i.amount) from public.pay_retro_items i where i.employee_id = p.employee_id and i.source_run = r.id and i.acc = '2450'), 0) b   -- given back, or decided against (dismissed)
      from public.penalties p join public.penalty_deductions d on d.penalty_id = p.id join public.payroll_runs r on r.id = d.run_id and r.status <> 'draft'
     where p.company_id = p_company and p.status = 'overturned' and (p_company in (select public.unscoped_cos()) or (p_company, p.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)) group by 1, 2, 3, 4) z
   where z.a - z.b > 0.004 order by z.y, z.m;
end $$;
revoke all on function public.fines_unreturned(uuid) from public, anon; grant execute on function public.fines_unreturned(uuid) to authenticated;
-- yes: into his next payroll, his settlement or a run of differences, out of the fines account; no: it was given back another way, and the list lets it go
create or replace function public.fine_return_set(p_run uuid, p_emp uuid, p_pay boolean) returns numeric language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; a numeric;
begin
  perform public.emps_scope_need(array[p_emp]); select * into r from public.payroll_runs where id = p_run for share;
  if r.id is null or not coalesce(public.has_role(r.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(r.company_id, array['pay'], p_emp); perform public.not_own_pay(r.company_id, p_emp);
  perform 1 from public.employees where id = p_emp for update;                  -- two clicks at once: one item
  select u.amount into a from public.fines_unreturned(r.company_id) u where u.run_id = p_run and u.employee_id = p_emp;
  if p_pay is null or a is null then raise exception 'اختيار غير صحيح'; end if;
  insert into public.pay_retro_items(company_id, employee_id, source_run, year, month, amount, status, note, acc, decided_by, decided_at)
    values (r.company_id, p_emp, r.id, r.year, r.month, a, case when p_pay then 'approved' else 'dismissed' end, 'رد غرامة أُلغيت بعد التظلم', '2450', (select auth.uid()), now());
  if p_pay then perform public.payroll_recalc_emp(p_emp); end if;
  return a;
end $$;
revoke all on function public.fine_return_set(uuid, uuid, boolean) from public, anon; grant execute on function public.fine_return_set(uuid, uuid, boolean) to authenticated;

/* ================= 5. smaller ones ================= */
-- E3: people of a shift shorter than eight hours while the hour is a day ÷ 8 and nobody has chosen it: said under the payroll
alter table public.companies add column if not exists hour_basis_on timestamptz;
select pg_temp.p78('hour_basis_set', $a$set hour_basis = p_mode where$a$, $n$set hour_basis = p_mode, hour_basis_on = now() where$n$);
select pg_temp.p78('payroll_ready', $a$'limited', lim and mine < tot,$a$, $n$'limited', lim and mine < tot,
    'short_day', case when r.status = 'draft' and exists(select 1 from public.companies c where c.id = r.company_id and c.hour_basis = 'day8' and c.hour_basis_on is null) then (select count(*) from public.payroll_lines l join public.employees e on e.id = l.employee_id
        left join public.departments d on d.id = e.department_id
        join lateral (select s.* from public.shifts s where s.company_id = e.company_id and (s.id = e.shift_id or s.id = d.shift_id or s.is_default) order by coalesce(s.id = e.shift_id, false) desc, coalesce(s.id = d.shift_id, false) desc limit 1) s on true
       where l.run_id = p_run and (not lim or (r.company_id, l.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
         and case when s.flex and s.req_min > 0 then s.req_min else (extract(epoch from s.end_time - s.start_time) / 60 + case when s.end_time <= s.start_time then 1440 else 0 end) end between 60 and 479) else 0 end,$n$);
-- H3: the cost centres as a list of names for whoever writes an employee's file; amounts and the rest stay with finance
create or replace function public.cost_center_names(p_company uuid) returns table(id uuid, code text, name text, name_en text, active boolean) language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select c.id, c.code, c.name, c.name_en, c.active from public.cost_centers c where c.company_id = p_company order by c.code;
end $$;
revoke all on function public.cost_center_names(uuid) from public, anon; grant execute on function public.cost_center_names(uuid) to authenticated;
