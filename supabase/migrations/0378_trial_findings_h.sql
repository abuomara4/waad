-- 0378: third round of the 500-person trial company (findings H, 2026-12-26). Payrolls of two months open at once, and what is entered after a draft was prepared.
--   a line says when it was worked out; a day, a fine, an earlier unpaid day or a shortfall is taken by one payroll only, whichever month is approved first
--   a line made of days that another approved payroll has counted is refused at the signature and at the approval, until it is recalculated; nothing is changed by itself
--   a fine taken by a payroll already marked paid was taken again by the next one (since 0029): it counts now
--   how twice is refused: approvals of one company wait for each other (one lock), and what a line holds is compared with the marks of the approved runs (days, items, fines,
--   advances). Not a unique constraint: approved months of before hold doubles and unknown first days, so it could not be built on them, and its refusal names nobody
--   a refusal always has a way out for one person: recalculation, or HR's word with a reason (payroll_line_accept); everybody else is paid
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
-- (and from which day the later ones, or his settlement, count attendance; near: the very next month, so that the days between belong here)
create or replace function public.pay_later(p_emp uuid, p_ms date) returns table(att_from date, unpaid numeric, sick_days numeric, sick numeric, near boolean) language sql stable security definer set search_path = public as $$
  with x as (select make_date(r.year, r.month, 1) m, case when l.att_through is null or l.ot_from is null or l.ot_from <= l.att_through then public.pay_line_from(r.id, p_emp) end f, l.absence_prev_days u, l.sick_prev_days d, l.sick_prev s
      from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) > p_ms
    union all select date_trunc('month', f.end_date)::date, (f.data->'last'->>'from')::date, 0, 0, 0 from public.final_settlements f where f.employee_id = p_emp and f.status in ('approved', 'paid') and f.end_date >= (p_ms + interval '1 month')::date)
  select min(x.f), coalesce(sum(x.u), 0), coalesce(sum(x.d), 0), coalesce(sum(x.s), 0), coalesce((array_agg(x.m order by x.f, x.m) filter (where x.f is not null))[1] = (p_ms + interval '1 month')::date, false) from x $$;
revoke all on function public.pay_counted_to(uuid, date, timestamptz), public.pay_line_from(uuid, uuid), public.pay_later(uuid, date) from public, anon, authenticated;

-- one approval at a time in a company, whatever is approved: what the other one took is seen
create or replace function public.pay_lock(p_company uuid) returns void language sql security definer set search_path = public as $$ select pg_advisory_xact_lock(hashtextextended('waad.pay:' || p_company::text, 0)) $$;
-- a week that crosses into a month his monthly payroll has paid pays its other part only: from which day, to which
alter table public.wage_week_lines add column if not exists pay_from date, add column if not exists pay_to date;
-- a day that a weekly payroll has paid (a daily worker made monthly): its wage, overtime and lateness are not the month's
create or replace function public.pay_week_day(p_emp uuid, p_day date) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.wage_week_lines l join public.wage_weeks w on w.id = l.week_id where l.employee_id = p_emp and w.status <> 'draft' and l.gross > 0 and p_day between coalesce(l.pay_from, w.week_start) and coalesce(l.pay_to, w.week_end)) $$;
-- unpaid days, and the cost of sick days, inside a stretch that another approved payroll has taken already
create or replace function public.pay_taken(p_emp uuid, p_kind text, p_from date, p_to date, p_run uuid default null) returns table(days numeric, weight numeric) language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when p_kind = 'sick' then 1 else k.part - k.refunded_part end), 0), coalesce(sum(k.weight), 0) from public.payroll_takes k join public.payroll_runs r on r.id = k.run_id
   where k.employee_id = p_emp and k.kind = p_kind and k.day between p_from and p_to and k.refunded_part < k.part and r.status <> 'draft' and r.id is distinct from p_run $$;
revoke all on function public.pay_lock(uuid), public.pay_week_day(uuid, date), public.pay_taken(uuid, text, date, date, uuid) from public, anon, authenticated;
-- the days of wage an off-cycle run pays (pay_days_run): known by their dates, so that no payroll pays them again and they leave the look-back list once approved
alter table public.pay_oc_lines add column if not exists wage_days datemultirange;
-- days a weekly payroll has paid are not paid again by the month, nor those an approved off-cycle run has paid
select pg_temp.p78('wage_month', $a$(coalesce(p_last, e.end_date) is null or coalesce(p_last, e.end_date) >= s.d)$a$, $n$(coalesce(p_last, e.end_date) is null or coalesce(p_last, e.end_date) >= s.d)
           and not exists(select 1 from public.wage_week_lines wl join public.wage_weeks wk on wk.id = wl.week_id where wl.employee_id = p_emp and wk.status <> 'draft' and wl.gross > 0 and s.d between coalesce(wl.pay_from, wk.week_start) and coalesce(wl.pay_to, wk.week_end))
           and not exists(select 1 from public.pay_oc_lines ol join public.pay_oc_runs ok_ on ok_.id = ol.run_id where ol.employee_id = p_emp and ok_.status <> 'draft' and ol.wage_days is not null and s.d <@ ol.wage_days)$n$);
-- attendance goes on from the day after the last one counted, also when that is inside this period (his last month ran to its end, then he stayed)
select pg_temp.p78('payroll_line_recalc', $a$  vas := case when prev_thr is not null and prev_thr + 1 < vps then prev_thr + 1 else vps end;$a$, $n$  vas := case when prev_thr is not null then prev_thr + 1 else vps end;$n$);
select pg_temp.p78('payroll_line_recalc', $a$status = 'approved' and from_date <= vpe and to_date >= vps;$a$, $n$status = 'approved' and from_date <= vpe and to_date >= vps;
  if ab > 0 then ab := greatest(0, ab - (select x_.days from public.pay_taken(p_emp, 'unpaid', vps, vpe, p_run) x_)); end if;$n$);
select pg_temp.p78('payroll_line_recalc', $a$  select * into sk from public.sick_deduction(p_emp, vps, vpe, g / 30);$a$, $n$  select greatest(0, s_.days - x_.days) days, greatest(0, s_.amount - round(x_.weight * g / 30, 2)) amount into sk from public.sick_deduction(p_emp, vps, vpe, g / 30) s_ cross join public.pay_taken(p_emp, 'sick', vps, vpe, p_run) x_;$n$);
-- the record of the days, by the same rule
select pg_temp.p78('payroll_takes_leave', $a$q.sub = 'unpaid' and q.status = 'approved' and q.from_date <= t and q.to_date >= f$a$, $n$q.sub = 'unpaid' and q.status = 'approved' and q.from_date <= t and q.to_date >= f and not exists(select 1 from public.payroll_takes o_ join public.payroll_runs or_ on or_.id = o_.run_id where o_.employee_id = p_emp and o_.kind = 'unpaid' and o_.day = g::date and o_.run_id <> p_run and or_.status <> 'draft' and o_.refunded_part < o_.part)$n$, 2);
select pg_temp.p78('payroll_takes_leave', $a$from public.sick_days_w(p_emp) s where s.day between f and t;$a$, $n$from public.sick_days_w(p_emp) s where s.day between f and t and not exists(select 1 from public.payroll_takes o_ join public.payroll_runs or_ on or_.id = o_.run_id where o_.employee_id = p_emp and o_.kind = 'sick' and o_.day = s.day and o_.run_id <> p_run and or_.status <> 'draft' and o_.refunded_part < o_.part);$n$);
-- loans over the monthly cap: what does not fit is left for the next month; an instalment of nothing was refused by the table and stopped the whole payroll
select pg_temp.p78('payroll_line_recalc', $a$    update public.advance_deductions ad set amount = greatest(0, least(x.amount, least(adv_sched, acap, room) - (x.running - x.amount)))
      from x where ad.run_id = p_run and ad.request_id = x.request_id;
    delete from public.advance_deductions where run_id = p_run and amount <= 0;$a$, $n$, y as (select x.request_id, least(x.amount, least(adv_sched, acap, room) - (x.running - x.amount)) v from x),
      z as (delete from public.advance_deductions ad using y where ad.run_id = p_run and ad.request_id = y.request_id and y.v <= 0)
    update public.advance_deductions ad set amount = y.v from y where ad.run_id = p_run and ad.request_id = y.request_id and y.v > 0;$n$);
do $$ declare x text; w text := 'not exists(select 1 from public.wage_week_lines wl_ join public.wage_weeks ww_ on ww_.id = wl_.week_id where wl_.employee_id = p_emp and ww_.status <> ''draft'' and wl_.gross > 0 and %s between coalesce(wl_.pay_from, ww_.week_start) and coalesce(wl_.pay_to, ww_.week_end))'; begin
  perform pg_temp.p78('ot_by_day', 'where a.employee_id = p_emp and a.day between p_from and p_to and a.ot_min > 0', 'where a.employee_id = p_emp and a.day between p_from and p_to and a.ot_min > 0 and ' || format(w, 'a.day'));
  perform pg_temp.p78('att_month', 'where a.employee_id = p_emp and a.day between p_ms and p_me', 'where a.employee_id = p_emp and a.day between p_ms and p_me and ' || format(w, 'a.day'), 2);
  foreach x in array array['att_month', 'att_month_days'] loop
    perform pg_temp.p78(x, 'and not exists(select 1 from public.attendance a where a.employee_id = p_emp and a.day = g::date)', 'and not exists(select 1 from public.attendance a where a.employee_id = p_emp and a.day = g::date) and ' || format(w, 'g::date')); end loop;
  perform pg_temp.p78('settle_month', 'where x.employee_id = p_emp and x.day between fr and p_end', 'where x.employee_id = p_emp and x.day between fr and p_end and not public.pay_week_day(p_emp, x.day)');
  perform pg_temp.p78('settle_month', 'from public.absent_dates(p_emp, fr, p_end) w)', 'from public.absent_dates(p_emp, fr, p_end) w where not public.pay_week_day(p_emp, w))');
  perform pg_temp.p78('settlement_calc', 'from public.absent_dates(p_emp, ms, p_end) a)', 'from public.absent_dates(p_emp, ms, p_end) a where not public.pay_week_day(p_emp, a))');
end $$;
-- the settlement by the same first day
select pg_temp.p78('settle_month', $a$  fr := greatest(e.hire_date, case when p_paid then thr + 1 when pv and thr + 1 < pp.ps then thr + 1 else pp.ps end);$a$, $n$  fr := greatest(e.hire_date, case when p_paid or pv or thr + 1 > pp.ps then coalesce(thr + 1, pp.ps) else pp.ps end);$n$);
select pg_temp.p78('settle_month', $a$then select * into sk from public.sick_deduction(p_emp, pp.ps, p_end, g / 30); sd := sk.days; sa := sk.amount; end if;$a$, $n$then select greatest(0, s_.days - x_.days) days, greatest(0, s_.amount - round(x_.weight * g / 30, 2)) amount into sk from public.sick_deduction(p_emp, pp.ps, p_end, g / 30) s_ cross join public.pay_taken(p_emp, 'sick', pp.ps, p_end) x_; sd := sk.days; sa := sk.amount; end if;$n$);
select pg_temp.p78('settle_month', $a$q.status = 'approved' and q.from_date <= p_end and q.to_date >= pp.ps$a$, $n$q.status = 'approved' and q.from_date <= p_end and q.to_date >= pp.ps and not exists(select 1 from public.payroll_takes o_ join public.payroll_runs or_ on or_.id = o_.run_id where o_.employee_id = p_emp and o_.kind = 'unpaid' and o_.day = g_::date and or_.status <> 'draft' and o_.refunded_part < o_.part)$n$);
-- a cutoff day moved: two closed periods may share days; a day of leave is owed once
do $$ begin
  perform pg_temp.p78('unpaid_leave_undeducted', '(select sum(greatest(0, least(q.to_date, c.t, coalesce(e.end_date, c.t)) - greatest(q.from_date, c.f, e.hire_date) + 1))
                from closed c cross join e join public.requests q on q.employee_id = e.id', '(select count(distinct g_::date)
                from closed c cross join e join public.requests q on q.employee_id = e.id cross join lateral generate_series(greatest(q.from_date, c.f, e.hire_date), least(q.to_date, c.t, coalesce(e.end_date, c.t)), interval ''1 day'') g_');
  perform pg_temp.p78('sick_undeducted', 'select r.year, r.month, coalesce(r.att_from, make_date(r.year, r.month, 1)) f,', 'select r.year, r.month, greatest(coalesce(r.att_from, make_date(r.year, r.month, 1)), max(coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval ''1 month - 1 day'')::date)) over (order by r.year, r.month rows between unbounded preceding and 1 preceding) + 1) f,');
end $$;
-- a joiner after the cutoff day of a month whose payroll is still open: that payroll never takes him, so this one pays his days; and once they are paid here, no
-- payroll of that month takes him (fs_covers), of his pay group or another
select pg_temp.p78('prev_days_due', $a$    if not p_leaver then return; end if;$a$, $n$    if not p_leaver and not exists(select 1 from public.payroll_runs r where r.company_id = e.company_id and r.year = extract(year from pms)::int and r.month = extract(month from pms)::int) then return; end if;$n$);
select pg_temp.p78('fs_covers', $a$select exists(select 1 from public.final_settlements f where$a$, $n$select exists(select 1 from public.payroll_lines x join public.payroll_runs y on y.id = x.run_id where x.employee_id = p_emp and x.arrears_days > 0 and y.status <> 'draft' and make_date(y.year, y.month, 1) = (p_ms + interval '1 month')::date)
   or exists(select 1 from public.final_settlements f where$n$);
select pg_temp.p78('payroll_line_recalc', $a$prev numeric := 0; ab_amt numeric;$a$, $n$pl record; prev numeric := 0; ab_amt numeric;$n$);
select pg_temp.p78('payroll_line_recalc', $a$  vae := least(vpe, public.riyadh_today() - 1);$a$, $n$  vae := least(vpe, public.riyadh_today() - 1);
  -- 0378: a later month approved first has counted these days already; nothing left = an empty stretch (from the day after its end)
  select * into pl from public.pay_later(p_emp, ms);
  if pl.att_from <= vas then vas := vae + 1; elsif pl.att_from <= vae then vae := pl.att_from - 1; elsif pl.near then vae := greatest(vae, least(pl.att_from - 1, public.riyadh_today() - 1)); end if;$n$);
select pg_temp.p78('payroll_line_recalc', $a$  prev := public.unpaid_leave_undeducted(p_emp, ms);$a$, $n$  prev := greatest(0, public.unpaid_leave_undeducted(p_emp, ms) - pl.unpaid);$n$);
select pg_temp.p78('payroll_line_recalc', $a$  select * into sp from public.sick_undeducted(p_emp, ms);$a$, $n$  select greatest(0, s_.days - pl.sick_days) days, greatest(0, s_.amount - pl.sick) amount into sp from public.sick_undeducted(p_emp, ms) s_;$n$);
select pg_temp.p78('payroll_line_recalc', $a$ot_from = vas, day_hours = v_h,$a$, $n$ot_from = vas, calc_at = clock_timestamp(), day_hours = v_h,$n$);
-- since 0029 only payrolls approved and not yet marked paid were counted: a fine was taken again after the wages were marked paid
select pg_temp.p78('payroll_line_recalc', $a$where x.penalty_id = p.id and rr.status = 'approved'), 0) due$a$, $n$where x.penalty_id = p.id and rr.status <> 'draft'), 0) due$n$);
select pg_temp.p78('payroll_carry_due', $a$where w.employee_id = p_emp), 0) - public.settled_back('carry', p_emp))$a$, $n$where w.employee_id = p_emp), 0) - public.settled_back('carry', p_emp)
    - coalesce((select sum(l.carry_in) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) >= p_before), 0))$n$);
-- a closed line closes every day it counted, also those before its own month
select pg_temp.p78('att_day_locked', $a$p_day between coalesce(r.att_from, make_date(r.year, r.month, 1))$a$, $n$p_day between least(coalesce(r.att_from, make_date(r.year, r.month, 1)), l.ot_from)$n$);
-- (and after its end: a line that went on to the first day of a later month approved before it)
select pg_temp.p78('att_day_locked', $a$and least(coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date),$a$, $n$and least(case when l.ot_from is not null and l.att_through > r.att_to then l.att_through else coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date) end,$n$);

-- HR's word for one person of a draft: his line is approved as it is, with the reason. One row for each thing counted twice that the word was given for: its kind, its
-- record, its amount. Anything new or changed asks again. The rows stay with the payroll after its approval, and in the audit log
create table if not exists public.payroll_line_words (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.payroll_runs(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  why text not null, ref text not null, amount numeric not null, qty numeric, month text, net numeric not null, reason text not null, by_user uuid, by_name text, at timestamptz not null default now(),
  unique (run_id, employee_id, why, ref));
create index if not exists payroll_line_words_co on public.payroll_line_words(company_id); create index if not exists payroll_line_words_emp on public.payroll_line_words(employee_id);
alter table public.payroll_line_words enable row level security; revoke all on public.payroll_line_words from public, anon, authenticated;
drop trigger if exists a0_ro_guard on public.payroll_line_words;
create trigger a0_ro_guard before insert or update or delete on public.payroll_line_words for each row execute function public.ro_guard();
drop trigger if exists audit_payroll_line_words on public.payroll_line_words;
create trigger audit_payroll_line_words after insert or update or delete on public.payroll_line_words for each row execute function public.audit_trigger();

-- what the lines of a draft hold that an approved payroll has taken, or that has no mark of its own, one row for each: overtime (att_ot), lateness (att_late) and absence
-- (att_abs) of days counted elsewhere, or a line whose days no longer say (att); wage days paid with the month before or by it (days); a week paid by the weekly payroll
-- (week); fines; advances; loans; returned or back-dated amounts (retro); earlier unpaid or sick days (prev); a shortfall (carry). ref = the record it concerns, amount =
-- what is counted twice, month = the payroll that took it. Set by set: it is asked at every signature. Only runs near the days of this draft are read
create or replace function public.payroll_stale_items(p_run uuid) returns table(employee_id uuid, why text, ref text, amount numeric, qty numeric, month text) language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs; ms date; me date; pp record; lo date;
begin
  select * into r from public.payroll_runs where id = p_run; if r.status is distinct from 'draft' then return; end if;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date; select * into pp from public.payroll_period(r.company_id, r.year, r.month);
  select (date_trunc('month', least(min(x.ot_from), pp.ps)) - interval '2 months')::date into lo from public.payroll_lines x where x.run_id = p_run;
  return query
  with l as materialized (select x.*, coalesce(x.calc_at, r.prepared_at) c_at from public.payroll_lines x where x.run_id = p_run and not x.calc_pending),
  o0 as materialized (select o_.id::text rid, x.employee_id e, make_date(o_.year, o_.month, 1) m, o_.approved_at ap, x.carry_in, x.absence_prev_days up, x.sick_prev sp, x.arrears_days ad, x.arrears - x.retro aa, x.ot_from, o_.att_from, x.ot_from is not null and x.ot_from > x.att_through nil,
      coalesce(x.att_through, least(coalesce(o_.att_to, (make_date(o_.year, o_.month, 1) + interval '1 month - 1 day')::date), (o_.approved_at at time zone 'Asia/Riyadh')::date)) t
      from public.payroll_runs o_ join public.payroll_lines x on x.run_id = o_.id where o_.company_id = r.company_id and o_.status <> 'draft' and make_date(o_.year, o_.month, 1) >= lo
    union all select f_.id::text, f_.employee_id, date_trunc('month', f_.end_date)::date, f_.approved_at, 0, 0, 0, 0, 0, (f_.data->'last'->>'from')::date, null, false, f_.end_date from public.final_settlements f_ where f_.company_id = r.company_id and f_.status in ('approved', 'paid') and f_.end_date >= lo and f_.data->'last'->>'from' is not null),
  -- a line from before 0375 kept no first day: it went on from the day after the last one counted before it
  o as materialized (select o0.*, coalesce(o0.ot_from, least(coalesce(o0.att_from, o0.m), max(o0.t) over (partition by o0.e order by o0.m rows between unbounded preceding and 1 preceding) + 1)) f from o0),
  n as materialized (select l.*, coalesce(l.ot_from, least(pp.ps, (select max(o.t) + 1 from o where o.e = l.employee_id and o.m < ms and o.ap <= l.c_at))) nf from l where l.att_ot_hours + l.late_min + l.att_absent_days > 0),
  ov as materialized (select n.employee_id e, o.rid, o.m, greatest(o.f, n.nf) f, least(o.t, n.att_through) t from n join o on o.e = n.employee_id and not o.nil and o.f <= n.att_through and o.t >= n.nf),
  -- the days that meet, person by person; as ranges, for looking every day up in the list of everybody took 22 s when 5,000 people met at once
  k as materialized (select n.*, q.rf, q.mo, q.mr, d.dot, d.dlt, d.cot, d.clt from n join (select ov.e, string_agg(ov.rid || ' ' || ov.f || ' ' || ov.t, ',' order by ov.f, ov.rid) rf, to_char(max(ov.m), 'YYYY-MM') mo, range_agg(daterange(ov.f, ov.t, '[]')) mr from ov group by 1) q on q.e = n.employee_id
     left join lateral (select range_agg(daterange(coalesce(wl.pay_from, w.week_start), coalesce(wl.pay_to, w.week_end), '[]')) wk from public.wage_week_lines wl join public.wage_weeks w on w.id = wl.week_id where wl.employee_id = n.employee_id and w.status <> 'draft' and wl.gross > 0) y on true
     cross join lateral (select coalesce(sum(a.ot_min) filter (where a.day <@ q.mr), 0) dot, coalesce(sum(a.late_min) filter (where a.day <@ q.mr), 0) dlt, coalesce(sum(a.ot_min), 0) cot, coalesce(sum(a.late_min), 0) clt
       from public.attendance a where a.employee_id = n.employee_id and a.day between n.nf and n.att_through and (y.wk is null or not a.day <@ y.wk) offset 0) d),
  z as (
  select k.employee_id e, 'att' w, k.rf rf, k.overtime + k.late_deduction + k.att_absence am, null::numeric qt, k.mo mo from k where round(k.cot / 60.0, 2) <> k.att_ot_hours or k.clt <> k.late_min
  union all
  select k.employee_id, 'att_ot', k.rf, round(k.overtime * k.att_ot_hours / nullif(k.att_ot_hours + k.overtime_hours, 0) * k.dot / k.cot, 2), round(k.dot / 60.0, 2), k.mo from k where k.dot > 0 and k.cot > 0 and round(k.cot / 60.0, 2) = k.att_ot_hours
  union all
  select k.employee_id, 'att_late', k.rf, round(k.late_deduction * k.dlt / k.clt, 2), k.dlt, k.mo from k where k.dlt > 0 and k.clt > 0 and k.clt = k.late_min and k.late_deduction > 0
  union all
  select k.employee_id, 'att_abs', k.rf, round(k.att_absence * least(1, g.n / k.att_absent_days), 2), g.n, k.mo from k cross join lateral (select count(*)::numeric n from public.att_month_days(k.employee_id, k.nf, k.att_through) d_ where d_ <@ k.mr) g
     where k.att_absent_days > 0 and k.att_absence > 0 and g.n > 0
  union all
  select l.employee_id, 'days', 'later ' || o.rid, o.aa, o.ad, to_char(o.m, 'YYYY-MM') from l join o on o.e = l.employee_id and o.m = (ms + interval '1 month')::date and o.ad > 0
  union all
  select l.employee_id, 'days', 'before', round((l.arrears - l.retro) * (l.arrears_days - coalesce(d.days, 0)) / l.arrears_days, 2), l.arrears_days - coalesce(d.days, 0), to_char(ms - 1, 'YYYY-MM') from l left join lateral public.prev_days_due(l.employee_id, ms, false) d on true where l.arrears_days > coalesce(d.days, 0)
  union all
  select l.employee_id, 'week', w.id::text, wl.gross, wl.days, to_char(w.week_start, 'YYYY-MM') from l join public.wage_week_lines wl on wl.employee_id = l.employee_id and wl.gross > 0 join public.wage_weeks w on w.id = wl.week_id and w.status <> 'draft' and w.approved_at > l.c_at and w.week_end >= least(pp.ps, l.ot_from) and w.week_start <= me
  union all
  select l.employee_id, 'days', 'oc ' || q.rid, q.am, l.paid_days - w_.days, to_char(ms, 'YYYY-MM') from l join (select ol.employee_id e, max(ol.run_id::text) rid, sum(ol.basic + ol.housing + ol.other) am from public.pay_oc_lines ol join public.pay_oc_runs ok_ on ok_.id = ol.run_id and ok_.status <> 'draft' and ok_.company_id = r.company_id
       where ol.wage_days && daterange(ms, me, '[]') group by 1) q on q.e = l.employee_id cross join lateral public.wage_month(l.employee_id, ms, me) w_ where l.paid_days > w_.days
  union all
  select l.employee_id, 'retro', coalesce((select md5(string_agg(i.id::text, ',' order by i.id)) from public.pay_retro_items i where i.employee_id = l.employee_id and i.status = 'approved'), '-'), l.retro - coalesce(i_.a, 0), null, (select to_char(max(make_date(y.year, y.month, 1)), 'YYYY-MM') from public.pay_retro_items i join public.payroll_runs y on y.id = i.settled_run where i.employee_id = l.employee_id and i.status = 'approved' and i.settled_run <> p_run)
     from l left join lateral (select sum(i.amount) a from public.pay_retro_items i where i.settled_run = p_run and i.employee_id = l.employee_id and i.status = 'approved') i_ on true where abs(l.retro - coalesce(i_.a, 0)) > 0.004
  union all
  select p.employee_id, 'fine', p.id::text, least(d.amount, d.amount + q.a - p.fine), null, q.mo from public.penalty_deductions d join public.penalties p on p.id = d.penalty_id
     cross join lateral (select coalesce(sum(x.amount), 0) a, to_char(max(make_date(y.year, y.month, 1)), 'YYYY-MM') mo from public.penalty_deductions x join public.payroll_runs y on y.id = x.run_id where x.penalty_id = p.id and y.status <> 'draft') q
     where d.run_id = p_run and d.amount + q.a > p.fine + 0.004
  union all
  select l.employee_id, 'fine', 'sum', l.penalty_fine - coalesce(q.a, 0), null, null from l left join (select p.employee_id e, sum(d.amount) a from public.penalty_deductions d join public.penalties p on p.id = d.penalty_id where d.run_id = p_run group by 1) q on q.e = l.employee_id where abs(l.penalty_fine - coalesce(q.a, 0)) > 0.004
  union all
  select l.employee_id, 'loan', 'sum', l.advance - coalesce(q.a, 0), null, null from l left join (select q_.employee_id e, sum(d.amount) a from public.advance_deductions d join public.requests q_ on q_.id = d.request_id where d.run_id = p_run group by 1) q on q.e = l.employee_id where abs(l.advance - coalesce(q.a, 0)) > 0.004
  union all
  select q.employee_id, 'loan', q.id::text, least(d.amount, -public.advance_remaining(q.id)), null, null from public.advance_deductions d join public.requests q on q.id = d.request_id where d.run_id = p_run and public.advance_remaining(q.id) < -0.004
  union all
  select a.employee_id, 'adv', a.id::text, least(x.amount, x.amount + public.leave_advance_taken(a.id) - a.amount), null, null from public.leave_advance_takes x join public.leave_advances a on a.id = x.advance_id where x.run_id = p_run and x.amount > a.amount - public.leave_advance_taken(a.id) + 0.004
  union all
  select a.employee_id, 'adv', a.id::text, least(x.amount, x.amount + public.housing_adv_taken(a.id) - a.amount), null, null from public.housing_adv_takes x join public.housing_advances a on a.id = x.advance_id where x.run_id = p_run and x.amount > a.amount - public.housing_adv_taken(a.id) + 0.004
  union all
  select l.employee_id, 'prev', 'unpaid', round(l.absence * least(l.absence_prev_days, l.absence_prev_days - q.d) / (l.absence_days + l.absence_prev_days), 2), least(l.absence_prev_days, l.absence_prev_days - q.d), null from l
     cross join lateral (select public.unpaid_leave_undeducted(l.employee_id, ms) - (select coalesce(sum(o.up), 0) from o where o.e = l.employee_id and o.m > ms) d) q where l.absence_prev_days > 0 and l.absence_prev_days > q.d + 0.004
  union all
  select l.employee_id, 'prev', 'sick', least(l.sick_prev, round(l.sick_prev - q.a, 2)), null, null from l
     cross join lateral (select (select s_.amount from public.sick_undeducted(l.employee_id, ms) s_) - (select coalesce(sum(o.sp), 0) from o where o.e = l.employee_id and o.m > ms) a) q where l.sick_prev > 0 and l.sick_prev > q.a + 0.004
  union all
  select l.employee_id, 'carry', 'sum', least(l.carry_in, l.carry_in - q.d), null, null from l cross join lateral (select public.payroll_carry_due(l.employee_id, ms) d) q where l.carry_in > 0 and l.carry_in > q.d + 0.004)
  select z.e, z.w, z.rf, coalesce(z.am, 0), z.qt, z.mo from z;
end $$;
-- without those HR has given a word for: the same kind, record and amount, on a line whose net has not moved since
create or replace function public.payroll_stale_rows(p_run uuid) returns table(employee_id uuid, why text) language sql stable security definer set search_path = public as $$
  select i.employee_id, i.why from public.payroll_stale_items(p_run) i
   where not exists(select 1 from public.payroll_line_words d join public.payroll_lines l on l.run_id = d.run_id and l.employee_id = d.employee_id and l.net = d.net where d.run_id = p_run and d.employee_id = i.employee_id and d.why = i.why and d.ref = i.ref and d.amount = i.amount) $$;
-- the same for the screen: whoever is refused, with each thing and its amount; and the words given, with who gave them and why. After the approval the words stay readable
create or replace function public.payroll_words_data(p_run uuid, p_lim boolean) returns jsonb language sql stable security definer set search_path = public as $$
  with r as (select company_id c, status from public.payroll_runs where id = p_run),
  i as materialized (select x.*, w.id wid from public.payroll_stale_items(p_run) x left join (public.payroll_line_words w join public.payroll_lines l on l.run_id = w.run_id and l.employee_id = w.employee_id and l.net = w.net)
      on w.run_id = p_run and w.employee_id = x.employee_id and w.why = x.why and w.ref = x.ref and w.amount = x.amount),
  v as (select * from i where not p_lim or ((select c from r), i.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
  select jsonb_build_object(
    'stale', coalesce((select jsonb_agg(z.j) from (select jsonb_build_object('emp', v.employee_id, 'why', jsonb_agg(distinct v.why), 'items', jsonb_agg(jsonb_build_object('why', v.why, 'ref', v.ref, 'amount', v.amount, 'qty', v.qty, 'month', v.month, 'said', v.wid is not null) order by v.why, v.ref)) j
        from v group by v.employee_id having bool_or(v.wid is null)) z), '[]'),
    'words', coalesce((select jsonb_agg(z.j order by z.a) from (select min(w.at) a, jsonb_build_object('emp', w.employee_id, 'reason', w.reason, 'by', w.by_name, 'at', min(w.at), 'items', jsonb_agg(jsonb_build_object('why', w.why, 'amount', w.amount, 'qty', w.qty, 'month', w.month) order by w.why, w.ref)) j
        from public.payroll_line_words w where w.run_id = p_run and ((select status from r) <> 'draft' or w.id in (select v.wid from v)) and (not p_lim or (w.company_id, w.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)) group by w.employee_id, w.reason, w.by_name) z), '[]')) $$;
revoke all on function public.payroll_stale_items(uuid), public.payroll_words_data(uuid, boolean) from public, anon, authenticated;
-- the way out that is always there: HR says why this line stays as it is, and the payroll goes on for everybody. Only after a recalculation has shown that it does not settle
-- the matter, and only for the things HR was shown (p_items, as payroll_check gave them)
create or replace function public.payroll_line_accept(p_run uuid, p_emp uuid, p_reason text, p_items jsonb default null) returns void language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; v numeric; v2 numeric; a jsonb; b jsonb;
begin
  perform public.emps_scope_need(array[p_emp]); perform public.pay_lock((select z_.company_id from public.payroll_runs z_ where z_.id = p_run)); select * into r from public.payroll_runs where id = p_run for update;
  if r.id is null or not coalesce(public.has_role(r.company_id, array['hr','admin','owner']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(r.company_id, array['pay'], p_emp); perform public.not_own_pay(r.company_id, p_emp);
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب اعتماد بنده كما هو'; end if;
  if not exists(select 1 from public.payroll_stale_rows(p_run) s where s.employee_id = p_emp) then raise exception 'اختيار غير صحيح'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('why', i.why, 'ref', i.ref, 'amount', i.amount) order by i.why, i.ref), '[]') into a from public.payroll_stale_items(p_run) i where i.employee_id = p_emp;
  select l.net into v from public.payroll_lines l where l.run_id = p_run and l.employee_id = p_emp;
  perform public.payroll_refresh(p_run, array[p_emp]);                         -- what a recalculation settles needs no word; refused = nothing of this stays
  select coalesce(jsonb_agg(jsonb_build_object('why', i.why, 'ref', i.ref, 'amount', i.amount) order by i.why, i.ref), '[]') into b from public.payroll_stale_items(p_run) i where i.employee_id = p_emp;
  select l.net into v2 from public.payroll_lines l where l.run_id = p_run and l.employee_id = p_emp;
  if a is distinct from b or v is distinct from v2 then raise exception 'أعد احتساب بنده أولا، ثم اكتب السبب لما يبقى' using errcode = '55000'; end if;
  if (select coalesce(jsonb_agg(jsonb_build_object('why', y->>'why', 'ref', y->>'ref', 'amount', (y->>'amount')::numeric) order by y->>'why', y->>'ref'), '[]') from jsonb_array_elements(case when jsonb_typeof(p_items) = 'array' then p_items else '[]' end) y) is distinct from b then
    raise exception 'تغيّر ما دخل من بنده في مسير آخر: راجعه من جديد ثم اكتب السبب' using errcode = '55000'; end if;
  delete from public.payroll_line_words where run_id = p_run and employee_id = p_emp;
  insert into public.payroll_line_words(run_id, employee_id, company_id, why, ref, amount, qty, month, net, reason, by_user, by_name)
    select p_run, p_emp, r.company_id, i.why, i.ref, i.amount, i.qty, i.month, v2, left(btrim(p_reason), 500), (select auth.uid()), public.signer_name(r.company_id) from public.payroll_stale_items(p_run) i where i.employee_id = p_emp;
end $$;
revoke all on function public.payroll_line_accept(uuid, uuid, text, jsonb) from public, anon; grant execute on function public.payroll_line_accept(uuid, uuid, text, jsonb) to authenticated;
-- at the approval: a word for something that is not there any more goes (the audit log keeps it); what stays is what was approved with it
create or replace function public.payroll_words_keep(p_run uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.payroll_line_words where run_id = p_run) then return; end if;
  delete from public.payroll_line_words w where w.run_id = p_run and not (exists(select 1 from public.payroll_lines l where l.run_id = p_run and l.employee_id = w.employee_id and l.net = w.net)
     and exists(select 1 from public.payroll_stale_items(p_run) i where i.employee_id = w.employee_id and i.why = w.why and i.ref = w.ref and i.amount = w.amount));
end $$;
revoke all on function public.payroll_words_keep(uuid) from public, anon, authenticated;

/* ================= 2. entered after the draft was prepared (H2): said, with a recalculation ================= */
-- basis: his pay basis; end / hire: his first or last day; wage: a raise or an allowance; leave: unpaid or sick leave, or leave over a day counted as absence; att: overtime, lateness or
-- a punch corrected on a day the line has counted; prev: days of the month before that are due now; new: he belongs in this payroll and is not in it;
-- late: days between this line and the approved one before or after it, or his settlement, that nobody would count; gap: days of the month before that no payroll will pay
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
  -- person by person through the index: joined as a set it read the whole attendance table (4 s with two years of 5,000 people)
  a as (select l.employee_id e, k.lt, k.ot, k.nw from l cross join lateral (select coalesce(sum(t.late_min), 0) lt, round(coalesce(sum(t.ot_min), 0) / 60.0, 2) ot, coalesce(bool_or(t.updated_at > l.c_at), false) nw from public.attendance t
         where t.employee_id = l.employee_id and t.day between l.ot_from and l.att_through and not exists(select 1 from public.wage_week_lines wl_ join public.wage_weeks ww_ on ww_.id = wl_.week_id where wl_.employee_id = l.employee_id and ww_.status <> 'draft' and wl_.gross > 0
           and t.day between coalesce(wl_.pay_from, ww_.week_start) and coalesce(wl_.pay_to, ww_.week_end)) offset 0) k where l.ot_from is not null),
  u as (select q.employee_id e, sum(greatest(0, least(q.to_date, case when l.z between ms and me then least(me, l.z) else vpe end) - greatest(q.from_date, vps, l.h) + 1)) n from l join public.requests q on q.employee_id = l.employee_id
         where q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved' and q.from_date <= me and q.to_date >= vps group by 1)
  select l.employee_id, case when l.h > pe then 'hire' else 'end' end from l where l.h > pe or l.z < ms
  union all
  -- monthly when this was worked out, daily now
  select l.employee_id, 'basis' from l where l.pb is distinct from 'monthly'
  union all
  select d.employee_id, case when d.kd is distinct from d.paid_days then case when d.h > ms then case when d.z between ms and me then 'end' else 'hire' end else 'end' end else 'wage' end from d where not (d.h > pe or coalesce(d.z < ms, false)) and (d.kd is distinct from d.paid_days or d.kg is distinct from d.gross)
  union all
  select w.employee_id, 'wage' from w where many and w.raised and not (w.h > pe or coalesce(w.z < ms, false))
  union all
  select l.employee_id, 'leave' from l left join u on u.e = l.employee_id where (coalesce(u.n, 0) > 0 or l.absence_days > 0) and greatest(0, coalesce(u.n, 0) - (select x_.days from public.pay_taken(l.employee_id, 'unpaid', vps, case when l.z between ms and me then me else vpe end, p_run) x_)) <> l.absence_days
  union all
  select distinct l.employee_id, 'leave' from l join public.requests q on q.employee_id = l.employee_id where q.kind = 'leave' and q.status = 'approved' and q.sub is distinct from 'unpaid' and q.decided_at > l.c_at and q.from_date <= least(me, coalesce(l.att_through, me))
     and q.to_date >= coalesce(l.ot_from, vps) and (q.sub = 'sick' or l.att_absent_days > 0)
  union all
  select a.e, 'att' from a join l on l.employee_id = a.e where a.lt <> l.late_min or a.ot <> l.att_ot_hours or (a.nw and l.att_absent_days > 0)
  union all
  select l.employee_id, case when k.days is null then 'gap' else 'prev' end from l left join lateral public.prev_days_due(l.employee_id, ms, false) k on true where l.h between pms and ms - 1 and (l.arrears_days < k.days
     or (k.days is null and l.arrears_days = 0 and not exists(select 1 from public.payroll_lines x join public.payroll_runs y on y.id = x.run_id where x.employee_id = l.employee_id and make_date(y.year, y.month, 1) = pms)
         and exists(select 1 from public.payroll_runs y where y.company_id = r.company_id and make_date(y.year, y.month, 1) = pms)))
  union all
  -- in the file with an earlier first day, and in no payroll of the month before though there was one
  select l.employee_id, 'gap' from l where l.h < pms and l.arrears_days = 0 and exists(select 1 from public.payroll_runs y where y.company_id = r.company_id and make_date(y.year, y.month, 1) = pms)
     and not exists(select 1 from public.payroll_lines x join public.payroll_runs y on y.id = x.run_id where x.employee_id = l.employee_id and make_date(y.year, y.month, 1) = pms) and not public.pay_week_day(l.employee_id, ms - 1)
  union all
  select l.employee_id, 'late' from l where l.att_through < public.riyadh_today() - 1 and (exists(select 1 from public.final_settlements f where f.employee_id = l.employee_id and f.status in ('approved', 'paid'))
     or exists(select 1 from public.payroll_lines x join public.payroll_runs y on y.id = x.run_id where x.employee_id = l.employee_id and y.status <> 'draft' and make_date(y.year, y.month, 1) > ms))
     and (select p_.att_from > l.att_through + 1 and (p_.near or l.att_through < least(vpe, public.riyadh_today() - 1)) from public.pay_later(l.employee_id, ms) p_)
  union all
  -- worked out while the month before was open, and that month was closed short of its end: the days between are in neither
  select l.employee_id, 'late' from l join (select x.employee_id e, max(coalesce(x.att_through, least(coalesce(y.att_to, (make_date(y.year, y.month, 1) + interval '1 month - 1 day')::date), (y.approved_at at time zone 'Asia/Riyadh')::date))) t from public.payroll_runs y join public.payroll_lines x on x.run_id = y.id
       where y.company_id = r.company_id and y.status <> 'draft' and make_date(y.year, y.month, 1) < ms and make_date(y.year, y.month, 1) >= ms - interval '6 months' group by 1) q on q.e = l.employee_id where l.ot_from <= l.att_through and l.ot_from > q.t + 1
  union all
  select e.id, 'new' from public.employees e where e.company_id = r.company_id and e.hire_date <= pe and (e.end_date is null or e.end_date >= ms) and e.pay_basis = 'monthly' and e.pay_group_id is not distinct from r.group_id
     and not exists(select 1 from public.payroll_lines x join public.payroll_runs y on y.id = x.run_id where x.employee_id = e.id and y.company_id = r.company_id and y.year = r.year and y.month = r.month) and not public.fs_covers(e.id, ms);
end $$;
revoke all on function public.payroll_stale_rows(uuid), public.payroll_changed_rows(uuid) from public, anon, authenticated;

-- the days of a month that somebody works by his file, less those a week (approved, or a draft with wages in it) or an off-cycle run has
create or replace function public.pay_days_free(p_emp uuid, p_ms date, p_oc_draft boolean default true) returns datemultirange language sql stable security definer set search_path = public as $$
  select case when x.f > x.t then '{}'::datemultirange else datemultirange(daterange(x.f, x.t, '[]'))
      - coalesce((select range_agg(daterange(coalesce(wl.pay_from, w.week_start), coalesce(wl.pay_to, w.week_end), '[]')) from public.wage_week_lines wl join public.wage_weeks w on w.id = wl.week_id where wl.employee_id = p_emp and w.week_end >= p_ms and w.week_start <= p_ms + 31 and (wl.gross > 0 or w.status = 'draft')), '{}'::datemultirange)
      - coalesce((select range_agg(g) from public.pay_oc_lines ol join public.pay_oc_runs o on o.id = ol.run_id cross join lateral unnest(ol.wage_days) g where ol.employee_id = p_emp and ol.wage_days is not null and (p_oc_draft or o.status <> 'draft')), '{}'::datemultirange) end
    from (select greatest(p_ms, e.hire_date) f, least((p_ms + interval '1 month - 1 day')::date, public.riyadh_today() - 1, coalesce(e.end_date, 'infinity'::date)) t from public.employees e where e.id = p_emp) x $$;
-- the wage of a stretch of days inside one month, by the payroll's own engine
create or replace function public.pay_days_wage(p_emp uuid, p_from date, p_to date) returns table(days int, basic numeric, housing numeric, other numeric, rate_basic numeric, rate_housing numeric) language sql stable security definer set search_path = public as $$
  select b.days - a.days, b.basic - a.basic, b.housing - a.housing, b.transport + b.allowances - a.transport - a.allowances, b.rate_basic, b.rate_housing from (select date_trunc('month', p_from)::date ms) m
    cross join lateral public.wage_month(p_emp, m.ms, (m.ms + interval '1 month - 1 day')::date, p_to) b cross join lateral public.wage_month(p_emp, m.ms, (m.ms + interval '1 month - 1 day')::date, p_from - 1) a $$;
-- monthly, then daily inside a month (or daily, monthly for some days, then daily again): the monthly payroll leaves him out, for it goes by his file today, and the weeks
-- have other days. The days before a week that has him are in neither: named with the monthly wage of those days, and never paid by themselves. Somebody who still has a
-- line in any payroll of that month is not here: that payroll is recalculated first (payroll_changed_rows, basis). When his pay basis changed is read from the audit log
create or replace function public.pay_basis_gap(p_company uuid, p_ms date) returns table(employee_id uuid, f date, t date, days int, amount numeric) language sql stable security definer set search_path = public as $$
  with x as materialized (select e.id, public.pay_days_free(e.id, p_ms, false) mr from public.employees e where e.company_id = p_company and e.pay_basis = 'daily' and e.hire_date < (p_ms + interval '1 month')::date
        and (exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = e.id and r.status <> 'draft' and l.paid_days > 0 and make_date(r.year, r.month, 1) = (p_ms - interval '1 month')::date)
          or exists(select 1 from public.audit_log a where a.entity_id = e.id::text and a.entity = 'employees' and a.action = 'update' and a.data->'new'->>'pay_basis' = 'monthly' and a.data->'old'->>'pay_basis' = 'daily' and a.at >= p_ms and a.at < p_ms + interval '2 months'))
        and not exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = e.id and make_date(r.year, r.month, 1) = p_ms)
        and not exists(select 1 from public.final_settlements s where s.employee_id = e.id and s.status in ('approved', 'paid'))),
  w as materialized (select x.id, max(coalesce(wl.pay_from, k.week_start)) l from x join public.wage_week_lines wl on wl.employee_id = x.id join public.wage_weeks k on k.id = wl.week_id and k.week_end >= p_ms and k.week_start < (p_ms + interval '1 month')::date group by 1)
  select x.id, lower(g), upper(g) - 1, k.days, k.basic + k.housing + k.other from x left join w on w.id = x.id cross join lateral unnest(x.mr) g cross join lateral public.pay_days_wage(x.id, lower(g), upper(g) - 1) k
   where (w.l is null or lower(g) < w.l) and k.days > 0 $$;
-- why days can not be paid by an off-cycle run: they are in a payroll of their month (open or approved), in the next one as first-month days, in a settlement, or in a week.
-- By number and not by date, for a payroll line keeps how many days it pays
create or replace function public.pay_days_taken(p_emp uuid, p_days datemultirange, p_run uuid) returns boolean language sql stable security definer set search_path = public as $$
  with m as (select date_trunc('month', lower(p_days))::date ms)
  select (select coalesce(sum(k.days), 0) from unnest(p_days) g cross join lateral public.pay_days_wage(p_emp, lower(g), upper(g) - 1) k)
       + (select coalesce(sum(l.paid_days), 0) from m join public.payroll_runs r on make_date(r.year, r.month, 1) = m.ms join public.payroll_lines l on l.run_id = r.id and l.employee_id = p_emp)
       + (select coalesce(sum(l.arrears_days), 0) from m join public.payroll_runs r on make_date(r.year, r.month, 1) = (m.ms + interval '1 month')::date join public.payroll_lines l on l.run_id = r.id and l.employee_id = p_emp)
       + (select coalesce(sum(case when date_trunc('month', f.end_date)::date = m.ms then coalesce((f.data->'last'->>'days')::numeric, 0) else 0 end + case when date_trunc('month', (f.data->'last'->>'prev_from')::date)::date = m.ms then coalesce((f.data->'last'->>'prev_days')::numeric, 0) else 0 end), 0)
            from m join public.final_settlements f on f.employee_id = p_emp and f.status in ('approved', 'paid'))
       > (select k.days from m cross join lateral public.wage_month(p_emp, m.ms, (m.ms + interval '1 month - 1 day')::date) k)
    or p_days && coalesce((select range_agg(daterange(coalesce(wl.pay_from, w.week_start), coalesce(wl.pay_to, w.week_end), '[]')) from public.wage_week_lines wl join public.wage_weeks w on w.id = wl.week_id where wl.employee_id = p_emp and wl.gross > 0), '{}'::datemultirange)
    or p_days && coalesce((select range_agg(g) from public.pay_oc_lines ol cross join lateral unnest(ol.wage_days) g where ol.employee_id = p_emp and ol.wage_days is not null and ol.run_id <> p_run), '{}'::datemultirange) $$;
revoke all on function public.pay_days_free(uuid, date, boolean), public.pay_days_wage(uuid, date, date), public.pay_basis_gap(uuid, date), public.pay_days_taken(uuid, datemultirange, uuid) from public, anon, authenticated;
-- the button beside the named days: an off-cycle run with exactly those days and their insurance, waiting for its two approvals like any other
create or replace function public.pay_days_run(p_company uuid, p_emp uuid, p_month date) returns uuid language plpgsql security definer set search_path = public as $$
declare e public.employees; ms date := date_trunc('month', p_month)::date; me date; mr datemultirange; id uuid; n int; g daterange; b numeric := 0; h numeric := 0; o numeric := 0; dd int := 0; k record; ge numeric; gr numeric; nw boolean;
begin
  perform public.emps_scope_need(array[p_emp]); perform public.pay_lock(p_company);
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح: إعداد المسير للموارد البشرية أو لمن فوّضه مديرها' using errcode = '42501'; end if;
  perform public.fp_need(p_company, array['pay'], p_emp); perform public.not_own_pay(p_company, p_emp);
  select * into e from public.employees x where x.id = p_emp and x.company_id = p_company; if not found then raise exception 'الموظف غير موجود في المنشأة'; end if;
  select l.run_id into id from public.pay_oc_lines l join public.pay_oc_runs r on r.id = l.run_id and r.status = 'draft' where l.employee_id = p_emp and l.wage_days && daterange(ms, (ms + interval '1 month')::date) limit 1;
  if id is not null then return id; end if;                                    -- prepared already: that one
  if exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id and r.status = 'draft' where l.employee_id = p_emp and make_date(r.year, r.month, 1) = ms) then
    raise exception 'له بند في مسير هذا الشهر المسودة: أعد احتساب المسير أولا' using errcode = '55000'; end if;
  me := (ms + interval '1 month - 1 day')::date;
  if e.pay_basis = 'daily' then select range_agg(daterange(x.f, x.t, '[]')) into mr from public.pay_basis_gap(p_company, ms) x where x.employee_id = p_emp;
  else
    -- the last days are the missing ones when an approved line has the first of them
    select coalesce(sum(l.paid_days), 0) into n from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = p_emp and make_date(r.year, r.month, 1) = ms;
    mr := public.pay_days_free(p_emp, ms); if n > 0 and not isempty(mr) then mr := mr * datemultirange(daterange(greatest(ms, e.hire_date) + n, null)); end if;
  end if;
  if mr is null or isempty(mr) or public.pay_days_taken(p_emp, mr, gen_random_uuid()) then raise exception 'لا أيام له في هذا الشهر بلا مسير' using errcode = '55000'; end if;
  for g in select unnest(mr) loop select * into k from public.pay_days_wage(p_emp, lower(g), upper(g) - 1); dd := dd + k.days; b := b + k.basic; h := h + k.housing; o := o + k.other; end loop;
  if b + h + o <= 0 then raise exception 'لا أيام له في هذا الشهر بلا مسير' using errcode = '55000'; end if;
  nw := public.gosi_is_new(e.gosi_new, e.hire_date);
  ge := round(public.gosi_emp_for(e, k.rate_basic, k.rate_housing, nw, me) * dd / 30.0, 2); gr := round(public.gosi_er_for(e, k.rate_basic, k.rate_housing, nw, me) * dd / 30.0, 2);
  id := public.pay_oc_create(p_company, 'correction', 'أيام لم تدخل في مسير', extract(year from ms)::int, extract(month from ms)::int);
  perform set_config('waad.pay_days', p_emp::text, true); perform public.pay_oc_set_line(id, p_emp, b, h, o, 0, 'أجر ' || dd || ' يوم'); perform set_config('waad.pay_days', '', true);
  update public.pay_oc_lines set wage_days = mr, gosi = ge, employer_gosi = gr, net = b + h + o - ge where run_id = id and employee_id = p_emp;
  return id;
end $$;
revoke all on function public.pay_days_run(uuid, uuid, date) from public, anon; grant execute on function public.pay_days_run(uuid, uuid, date) to authenticated;
-- a wage typed by hand for days that are named, or that still stand in a payroll waiting to be recalculated, would be paid without anybody knowing which days it is
select pg_temp.p78('pay_oc_set_line', $a$  if r.kind = 'settlement' and coalesce(current_setting('waad.fs_line', true), '') <> p_emp::text then$a$, $n$  if p_basic + p_housing > 0 and e.pay_basis = 'daily' and coalesce(current_setting('waad.pay_days', true), '') <> p_emp::text
     and not exists(select 1 from public.pay_oc_lines ol where ol.run_id = p_run and ol.employee_id = p_emp and ol.wage_days is not null and p_basic <= ol.basic and p_housing <= ol.housing) then
    if exists(select 1 from public.payroll_lines l_ join public.payroll_runs r_ on r_.id = l_.run_id and r_.status = 'draft' where l_.employee_id = p_emp) then raise exception 'له بند في مسير هذا الشهر المسودة: أعد احتساب المسير أولا' using errcode = '55000'; end if;
    if exists(select 1 from generate_series(0, 3) m_ cross join lateral public.pay_basis_gap(r.company_id, (date_trunc('month', public.riyadh_today()) - make_interval(months => m_))::date) b_ where b_.employee_id = p_emp) then
      raise exception 'له أيام لم تدخل في مسير: أعدّها بزر «صرف هذه الأيام» من المسير أو من «الأثر الرجعي للرواتب»' using errcode = '55000'; end if;
  end if;
  if r.kind = 'settlement' and coalesce(current_setting('waad.fs_line', true), '') <> p_emp::text then$n$);
-- asked again when the run is approved: meanwhile a payroll may have taken the days
select pg_temp.p78('pay_oc_approve', $a$  perform public.pay_oc_settled(p_run);$a$, $n$  if exists(select 1 from public.pay_oc_lines l where l.run_id = p_run and l.wage_days is not null and public.pay_days_taken(l.employee_id, l.wage_days, p_run)) then
    raise exception 'في المسير أيام دخلت في مسير شهري أو أسبوعي: أعد احتساب ذلك المسير أو احذف البند من هذا' using errcode = '55000'; end if;
  perform public.pay_oc_settled(p_run);$n$);
-- told with the payroll and asked again at the moment of approval
select pg_temp.p78('payroll_check_data', $a$return '{"settle_miss": [], "kept": []}'; end if;$a$, $n$return '{"settle_miss": [], "kept": [], "changed": [], "earlier": [], "basis": []}'::jsonb || public.payroll_words_data(p_run, p_lim); end if;$n$);
select pg_temp.p78('payroll_check_data', $a$  return jsonb_build_object('settle_miss',$a$, $n$  return public.payroll_words_data(p_run, p_lim) || jsonb_build_object('basis', coalesce((select jsonb_agg(jsonb_build_object('emp', b.employee_id, 'from', b.f, 'to', b.t, 'days', b.days, 'amount', b.amount)) from public.pay_basis_gap(r.company_id, ms) b
        join public.employees e on e.id = b.employee_id and e.pay_group_id is not distinct from r.group_id where not p_lim or (r.company_id, b.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)), '[]'),
    'changed', coalesce((select jsonb_agg(jsonb_build_object('emp', z.employee_id, 'why', z.w)) from (select s.employee_id, jsonb_agg(distinct s.why) w from public.payroll_changed_rows(p_run) s
        where not p_lim or (r.company_id, s.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_) group by 1) z), '[]'),
    'earlier', coalesce((select jsonb_agg(to_char(make_date(y.year, y.month, 1), 'YYYY-MM') order by y.year, y.month) from public.payroll_runs y where y.company_id = r.company_id and y.status = 'draft' and y.group_id is not distinct from r.group_id and make_date(y.year, y.month, 1) < ms
        and exists(select 1 from public.payroll_lines l where l.run_id = y.id)), '[]')) || jsonb_build_object('settle_miss',$n$);
-- refused at the signatures and at the approval, by whichever screen or call
create or replace function public.payroll_stale_stop(p_run uuid) returns void language plpgsql stable security definer set search_path = public as $$
declare n int;
begin
  select count(distinct s.employee_id) into n from public.payroll_stale_rows(p_run) s;
  if n > 0 then raise exception 'في المسير % من الموظفين حُسبت لهم أيام أو حسميات دخلت في مسير معتمد آخر: اضغط «إعادة الاحتساب» ثم اعتمده، ومن بقي منهم فاكتب سبب اعتماد بنده كما هو', n using errcode = '55000'; end if;
end $$;
revoke all on function public.payroll_stale_stop(uuid) from public, anon, authenticated;
select pg_temp.p78('payroll_approve', $a$  select * into r from public.payroll_runs where id = p_run for update;$a$, $n$  perform public.pay_lock((select z_.company_id from public.payroll_runs z_ where z_.id = p_run)); select * into r from public.payroll_runs where id = p_run for update;$n$);
select pg_temp.p78('payroll_solo_approve', $a$  select * into r from public.payroll_runs where id = p_run;$a$, $n$  perform public.pay_lock((select z_.company_id from public.payroll_runs z_ where z_.id = p_run)); select * into r from public.payroll_runs where id = p_run;$n$);
select pg_temp.p78('settlement_act', $a$  select * into f from public.final_settlements where id = p_id for update;$a$, $n$  perform public.pay_lock((select z_.company_id from public.final_settlements z_ where z_.id = p_id)); select * into f from public.final_settlements where id = p_id for update;$n$);
select pg_temp.p78('pay_oc_approve', $a$  select * into r from public.pay_oc_runs where id = p_run for update;$a$, $n$  perform public.pay_lock((select z_.company_id from public.pay_oc_runs z_ where z_.id = p_run)); select * into r from public.pay_oc_runs where id = p_run for update;$n$);
-- the weekly payroll: days inside a month his monthly payroll has paid are not counted; a week worked out before that approval is prepared again first
-- and whoever works a payroll out takes the same lock first: an approval of a settlement and a recalculation took the same rows in opposite order
do $$ declare x text; w text := '  perform public.pay_lock((select z_.company_id from public.payroll_runs z_ where z_.id = p_run)); select * into r from public.payroll_runs where id = p_run for update;'; begin
  foreach x in array array['payroll_sign', 'payroll_prepare_continue', 'payroll_set_line'] loop perform pg_temp.p78(x, '  select * into r from public.payroll_runs where id = p_run for update;', w); end loop;
  perform pg_temp.p78('payroll_kept_set', 'perform public.emps_scope_need(array[p_emp]); select * into r', 'perform public.emps_scope_need(array[p_emp]); perform public.pay_lock((select z_.company_id from public.payroll_runs z_ where z_.id = p_run)); select * into r');
  perform pg_temp.p78('payroll_prepare', '  select id into rid from public.payroll_runs where company_id = p_company', '  perform public.pay_lock(p_company); select id into rid from public.payroll_runs where company_id = p_company');
  perform pg_temp.p78('payroll_recalc_emp', '  for x in select l.run_id', '  perform public.pay_lock((select e_.company_id from public.employees e_ where e_.id = p_emp)); for x in select l.run_id');
end $$;
alter table public.wage_week_lines add column if not exists calc_at timestamptz default clock_timestamp();
select pg_temp.p78('wage_week_prepare', $a$and a.check_in is not null) z;$a$, $n$and a.check_in is not null
         and not exists(select 1 from public.payroll_lines pl join public.payroll_runs pr on pr.id = pl.run_id where pl.employee_id = e.id and pr.status <> 'draft' and pl.paid_days > 0 and make_date(pr.year, pr.month, 1) = date_trunc('month', a.day)::date)
         and not exists(select 1 from public.pay_oc_lines ol join public.pay_oc_runs o_ on o_.id = ol.run_id where ol.employee_id = e.id and o_.status <> 'draft' and a.day <@ ol.wage_days)) z;$n$);
select pg_temp.p78('wage_week_prepare', $a$set att_days = excluded.att_days, rate = excluded.rate,$a$, $n$set calc_at = clock_timestamp(), att_days = excluded.att_days, rate = excluded.rate,$n$);
select pg_temp.p78('wage_week_prepare', $a$  return wid;$a$, $n$  update public.wage_week_lines l set pay_from = case when m.a then date_trunc('month', we)::date end, pay_to = case when m.b then (date_trunc('month', we) - interval '1 day')::date end from (select wl.employee_id e,
      exists(select 1 from public.payroll_lines pl join public.payroll_runs pr on pr.id = pl.run_id where pl.employee_id = wl.employee_id and pr.status <> 'draft' and pl.paid_days > 0 and make_date(pr.year, pr.month, 1) = date_trunc('month', p_start)::date) a,
      exists(select 1 from public.payroll_lines pl join public.payroll_runs pr on pr.id = pl.run_id where pl.employee_id = wl.employee_id and pr.status <> 'draft' and pl.paid_days > 0 and make_date(pr.year, pr.month, 1) = date_trunc('month', we)::date) b
      from public.wage_week_lines wl where wl.week_id = wid) m where l.week_id = wid and l.employee_id = m.e and date_trunc('month', p_start) <> date_trunc('month', we);
  return wid;$n$);
select pg_temp.p78('wage_week_approve', $a$  select * into w from public.wage_weeks where id = p_week for update;$a$, $n$  perform public.pay_lock((select z_.company_id from public.wage_weeks z_ where z_.id = p_week)); select * into w from public.wage_weeks where id = p_week for update;
  if w.status = 'draft' and exists(select 1 from public.wage_week_lines l join public.payroll_lines pl on pl.employee_id = l.employee_id join public.payroll_runs pr on pr.id = pl.run_id where l.week_id = p_week and l.att_days > 0 and pl.paid_days > 0 and pr.status <> 'draft'
      and pr.approved_at > l.calc_at and make_date(pr.year, pr.month, 1) <= w.week_end and (make_date(pr.year, pr.month, 1) + interval '1 month')::date > w.week_start)
     or w.status = 'draft' and exists(select 1 from public.wage_week_lines l join public.pay_oc_lines ol on ol.employee_id = l.employee_id and ol.wage_days && daterange(w.week_start, w.week_end, '[]') join public.pay_oc_runs o_ on o_.id = ol.run_id and o_.status <> 'draft' and o_.approved_at > l.calc_at
      where l.week_id = p_week and l.att_days > 0) then
    raise exception 'دخلت أيام من هذا الأسبوع في مسير آخر معتمد: أعد إعداد مسير الأسبوع ثم اعتمده' using errcode = '55000'; end if;$n$);
select pg_temp.p78('payroll_approve', $a$  if t.c = 0 then raise exception 'المسير فارغ'; end if;$a$, $n$  if t.c = 0 then raise exception 'المسير فارغ'; end if;
  perform public.payroll_stale_stop(p_run); perform public.payroll_words_keep(p_run);   -- 0378$n$);
select pg_temp.p78('payroll_sign', $a$then raise exception 'المسير فارغ'; end if;$a$, $n$then raise exception 'المسير فارغ'; end if;
  perform public.payroll_stale_stop(p_run);   -- 0378$n$);
-- recalculation of the people named, 400 at a time; what was typed in their lines stays. Whoever does not belong in the payroll any more leaves it
create or replace function public.payroll_refresh(p_run uuid, p_emps uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; x uuid; n int := 0; ms date; pe date;
begin
  perform public.emps_scope_need(p_emps); perform public.pay_lock((select z_.company_id from public.payroll_runs z_ where z_.id = p_run)); select * into r from public.payroll_runs where id = p_run for update;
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

-- a back-dated raise of a day or two may owe more insurance (counted by the month) than it brings: such a person waits for the monthly payroll, and the run is filled for
-- everybody else instead of being refused
select pg_temp.p78('pay_oc_fill_retro', $a$            group by i.employee_id loop$a$, $n$            group by i.employee_id having sum(i.amount) >= sum(i.gosi) loop$n$);

/* ================= 3. what approved payrolls counted twice, for HR to look at (H1). Reads only ================= */
-- For a big company the screen asks part by part (p_part of p_parts), so that no call comes near the time limit. One row for each person, month and kind. ot = paid to him twice; the others = taken from him twice. The month is that of the payroll approved later
create or replace function public.payroll_twice(p_company uuid, p_months int default 24, p_part int default 0, p_parts int default 1) returns table(employee_id uuid, year int, month int, kind text, qty numeric, amount numeric) language plpgsql stable security definer set search_path = public as $$
declare since date;
begin
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(p_company, array['pay']);
  since := (date_trunc('month', public.riyadh_today()) - make_interval(months => greatest(1, least(coalesce(p_months, 24), 60))))::date;
  return query
  with r as materialized (select z.id, z.year y, z.month m, z.group_id gid, z.approved_at ap, make_date(z.year, z.month, 1) ms, z.att_from, z.att_to, z.prepared_at from public.payroll_runs z where z.company_id = p_company and z.status <> 'draft' and make_date(z.year, z.month, 1) >= since),
  l00 as materialized (select l.*, r.y, r.m, r.ms, r.ap, r.att_from raf, r.prepared_at pa, coalesce(l.att_through, least(coalesce(r.att_to, (r.ms + interval '1 month - 1 day')::date), (r.ap at time zone 'Asia/Riyadh')::date - 1)) t
      from r join public.payroll_lines l on l.run_id = r.id where (p_parts <= 1 or abs(hashtext(l.employee_id::text)::bigint) % p_parts = p_part) and (p_company in (select public.unscoped_cos()) or (p_company, l.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))),
  l0 as materialized (select l00.*, max(l00.t) over (partition by l00.employee_id order by l00.ms rows between unbounded preceding and 1 preceding) + 1 nx from l00),
  -- lines from before 0375 keep no first day: it went on from the day after the last one counted before it. It is worked out one by one only where another month was approved after this one was prepared
  l as materialized (select l0.*, coalesce(l0.ot_from, case when exists(select 1 from r where r.ms < l0.ms and (l0.pa is null or r.ap > l0.pa)) then public.pay_line_from(l0.run_id, l0.employee_id) else least(coalesce(l0.raf, l0.ms), l0.nx) end) f from l0),
  c as materialized (select distinct q.employee_id e from (select l.employee_id, l.f, max(l.t) over (partition by l.employee_id order by l.f, l.run_id rows between unbounded preceding and 1 preceding) mt from l where l.f <= l.t) q where q.mt >= q.f),   -- whoever has any two stretches that meet
  pr as materialized (select b.employee_id e, b.run_id br, greatest(a.f, b.f) af, least(a.t, b.t) atx from c join l b on b.employee_id = c.e join l a on a.employee_id = b.employee_id and a.run_id <> b.run_id and a.ap < b.ap and a.f <= b.t and a.t >= b.f and a.f <= a.t and b.f <= b.t),
  dd as (select br, e, sum(ot_min) ot, sum(late_min) lt from (select distinct pr.br, pr.e, t.day, t.ot_min, t.late_min from pr cross join lateral (select a_.day, a_.ot_min, a_.late_min from public.attendance a_ where a_.employee_id = pr.e and a_.day between pr.af and pr.atx and a_.ot_min + a_.late_min > 0 offset 0) t) z group by 1, 2),
  da as (select dd.*, (select sum(t.ot_min) from public.attendance t where t.employee_id = dd.e and t.day between b.f and b.t) ota, (select sum(t.late_min) from public.attendance t where t.employee_id = dd.e and t.day between b.f and b.t) lta from dd join l b on b.run_id = dd.br and b.employee_id = dd.e),
  tk as materialized (select k.run_id, k.employee_id e, k.kind kn, k.day, k.part - k.refunded_part p, k.amount - k.refunded am, k.weight w, l0.y, l0.m, l0.ap from public.payroll_takes k join l0 on l0.run_id = k.run_id and l0.employee_id = k.employee_id where k.company_id = p_company),
  ab as materialized (select l.* from l join (select distinct pr.e, pr.br from pr) q on q.e = l.employee_id and q.br = l.run_id where l.att_absence > 0 and l.att_absent_days > 0 and not exists(select 1 from tk where tk.run_id = l.run_id and tk.e = l.employee_id and tk.kn = 'absent')),
  out_ as (
    select b.employee_id e, b.y, b.m, 'ot' k, round(da.ot / 60.0, 2) q, round(b.overtime * b.att_ot_hours / nullif(b.att_ot_hours + b.overtime_hours, 0) * (da.ot::numeric / da.ota), 2) am from da join l b on b.run_id = da.br and b.employee_id = da.e where da.ot > 0 and b.overtime > 0
    union all select b.employee_id, b.y, b.m, 'late', da.lt, round(b.late_deduction * (da.lt::numeric / da.lta), 2) from da join l b on b.run_id = da.br and b.employee_id = da.e where da.lt > 0 and b.late_deduction > 0
    union all select x.e, x.y, x.m, 'absent', sum(x.p), sum(x.am) from tk x where x.kn = 'absent' and x.p > 0 and exists(select 1 from pr where pr.e = x.e and pr.br = x.run_id and x.day between pr.af and pr.atx) group by 1, 2, 3
    -- a line whose days of absence could not be told one by one (0370)
    union all select b.employee_id, b.y, b.m, 'absent', g.n, round(b.att_absence * least(1, g.n / b.att_absent_days), 2) from ab b cross join lateral (select count(*)::numeric n from public.att_month_days(b.employee_id, b.f, b.t) d_ where exists(select 1 from pr where pr.e = b.employee_id and pr.br = b.run_id and d_ between pr.af and pr.atx)) g where g.n > 0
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
  select o.e, o.y, o.m, o.k, sum(o.q), sum(o.am) from (select * from out_
    -- a returned or back-dated amount standing in two payrolls: the line holds more than the items that are its own
    union all select l0.employee_id, l0.y, l0.m, 'retro', null, l0.retro - coalesce(i.a, 0) from l0 left join lateral (select sum(i_.amount) a from public.pay_retro_items i_ where i_.settled_run = l0.run_id and i_.employee_id = l0.employee_id and i_.status = 'approved') i on true
       where l0.retro > coalesce(i.a, 0) + 0.004
    -- the days of his first month paid with the next one and by their own month too
    union all select b.employee_id, b.y, b.m, 'days', b.arrears_days, b.arrears - b.retro from l0 b join l0 a on a.employee_id = b.employee_id and a.ms = (b.ms - interval '1 month')::date where b.arrears_days > 0 and a.paid_days > 0
    -- the days of his first month in no payroll at all, though the month and the next one are closed
    union all select b.employee_id, extract(year from e.hire_date)::int, extract(month from e.hire_date)::int, 'missed', k.days, k.basic + k.housing + k.transport + k.allowances from l0 b join public.employees e on e.id = b.employee_id and date_trunc('month', e.hire_date)::date = (b.ms - interval '1 month')::date
       cross join lateral public.wage_month(b.employee_id, (b.ms - interval '1 month')::date, b.ms - 1) k
       where b.arrears_days = 0 and k.days > 0 and exists(select 1 from r where r.ms = (b.ms - interval '1 month')::date) and not exists(select 1 from public.payroll_lines a join public.payroll_runs ar on ar.id = a.run_id where a.employee_id = b.employee_id and make_date(ar.year, ar.month, 1) = (b.ms - interval '1 month')::date)
         and e.hire_date > (select max(coalesce(r.att_to, r.ms + 27)) from r where r.ms = (b.ms - interval '1 month')::date)
         and not exists(select 1 from public.final_settlements f where f.employee_id = b.employee_id and f.status in ('approved', 'paid') and f.data->'last' ? 'prev')
    -- a month closed with fewer days than he has in it by his file today (a last day withdrawn, a first day moved back)
    union all select b.employee_id, b.y, b.m, 'missed', k.days - b.paid_days, k.basic + k.housing + k.transport + k.allowances - b.gross from l0 b join public.employees e on e.id = b.employee_id and e.pay_basis = 'monthly' cross join lateral public.wage_month(b.employee_id, b.ms, (b.ms + interval '1 month - 1 day')::date) k
       where b.paid_days < 30 and k.days > b.paid_days
    -- a month closed without somebody whose file was here and who worked in it
    union all select e.id, r.y, r.m, 'missed', k.days, k.basic + k.housing + k.transport + k.allowances from r join public.employees e on e.company_id = p_company and e.pay_basis = 'monthly' and e.pay_group_id is not distinct from r.gid and e.created_at < r.ap
         and e.hire_date <= least(coalesce(r.att_to, r.ms + 27), (r.ms + interval '1 month - 1 day')::date) and (e.end_date is null or e.end_date >= r.ms) cross join lateral public.wage_month(e.id, r.ms, (r.ms + interval '1 month - 1 day')::date) k
       where (p_parts <= 1 or abs(hashtext(e.id::text)::bigint) % p_parts = p_part) and k.days > 0 and not exists(select 1 from public.payroll_lines x join public.payroll_runs y_ on y_.id = x.run_id where x.employee_id = e.id and y_.year = r.y and y_.month = r.m) and not public.fs_covers(e.id, r.ms)
         and (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
    -- monthly, then daily inside the month: the days before his first week
    union all select b.employee_id, r.y, r.m, 'missed', b.days, b.amount from r cross join lateral public.pay_basis_gap(p_company, r.ms) b join public.employees e on e.id = b.employee_id and e.pay_group_id is not distinct from r.gid
       where (p_parts <= 1 or abs(hashtext(b.employee_id::text)::bigint) % p_parts = p_part) and (p_company in (select public.unscoped_cos()) or (p_company, b.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
    -- days an approved off-cycle run paid, and the month too
    union all select b.employee_id, b.y, b.m, 'oc', b.paid_days - k.days, round(q.am * least(1, (b.paid_days - k.days)::numeric / nullif(q.dd, 0)), 2) from l0 b join (select ol.employee_id e, date_trunc('month', lower(ol.wage_days))::date ms, sum(ol.basic + ol.housing + ol.other) am, sum((select sum(upper(g) - lower(g)) from unnest(ol.wage_days) g)) dd
         from public.pay_oc_lines ol join public.pay_oc_runs o_ on o_.id = ol.run_id and o_.status <> 'draft' and o_.company_id = p_company where ol.wage_days is not null group by 1, 2) q on q.e = b.employee_id and q.ms = b.ms
       cross join lateral public.wage_month(b.employee_id, b.ms, (b.ms + interval '1 month - 1 day')::date) k where b.paid_days > k.days
    -- a week paid by the weekly payroll inside a month paid whole
    union all select b.employee_id, b.y, b.m, 'week', sum(n.d), sum(round(wl.gross * n.d / wl.days, 2)) from l0 b join public.wage_week_lines wl on wl.employee_id = b.employee_id and wl.gross > 0 and wl.days > 0 join public.wage_weeks w on w.id = wl.week_id and w.status <> 'draft'
         and w.week_end >= b.ms and w.week_start < (b.ms + interval '1 month')::date
       cross join lateral (select greatest(0, wl.days - (select count(*) from public.attendance a where a.employee_id = b.employee_id and a.check_in is not null and a.day between w.week_start and w.week_end and date_trunc('month', a.day)::date <> b.ms))::numeric d) n where n.d > 0 and b.paid_days = 30 group by 1, 2, 3) o where o.am > 0.004 group by 1, 2, 3, 4 order by 2, 3, 1, 4;
end $$;
revoke all on function public.payroll_twice(uuid, int, int, int) from public, anon; grant execute on function public.payroll_twice(uuid, int, int, int) to authenticated;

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

-- back-dated raises: the cheap test first, then the costly one for whoever passes it (the planner did it the other way round: 40 s for 5,000 people); for hundreds
-- at once only their number is said
select pg_temp.p78('payroll_ready', $a$coalesce((select jsonb_agg(e.id order by e.emp_no) from public.payroll_lines l join public.employees e on e.id = l.employee_id
       where l.run_id = p_run and (not lim or (r.company_id, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
         and (exists(select 1 from public.salary_history h where h.employee_id = e.id and h.wage_change and h.effective_on < make_date(r.year, r.month, 1) and h.created_at > now() - interval '12 months')
           or exists(select 1 from public.employee_allowances a where a.employee_id = e.id and a.start_on < make_date(r.year, r.month, 1) and a.created_at > now() - interval '12 months'))
         and public.raise_unpaid(e.id)), '[]') else '[]' end,$a$, $n$coalesce((with q_ as materialized (select e.id, e.emp_no from public.payroll_lines l join public.employees e on e.id = l.employee_id
       where l.run_id = p_run and (not lim or (r.company_id, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
         and (exists(select 1 from public.salary_history h where h.employee_id = e.id and h.wage_change and h.effective_on < make_date(r.year, r.month, 1) and h.created_at > now() - interval '12 months')
           or exists(select 1 from public.employee_allowances a where a.employee_id = e.id and a.start_on < make_date(r.year, r.month, 1) and a.created_at > now() - interval '12 months')))
       select case when (select count(*) from q_) > 300 then to_jsonb((select count(*) from q_)) else (select jsonb_agg(q_.id order by q_.emp_no) from q_ where public.raise_unpaid(q_.id)) end), '[]') else '[]' end,$n$);

-- the first preparation of 5,000 people: its 400 lines read every index and attendance page from disk for the first time (16 s seen, against a limit of 8 s), and each new line
-- was written twice. A line is now born waiting, and a call stops after four seconds: the screen asks for the rest, as it does for more than 400
select pg_temp.p78('payroll_prepare', $a$insert into public.payroll_lines(run_id, employee_id, basic, housing, transport, gross, net)
  select rid, x.id, 0, 0, 0, 0, 0 from$a$, $n$insert into public.payroll_lines(run_id, employee_id, basic, housing, transport, gross, net, calc_pending)
  select rid, x.id, 0, 0, 0, 0, 0, true from$n$);
select pg_temp.p78('payroll_prepare', $a$set calc_pending = true where run_id = rid;$a$, $n$set calc_pending = true where run_id = rid and not calc_pending;$n$);
select pg_temp.p78('payroll_prepare', $a$declare v_done uuid[] := '{}';$a$, $n$declare v_t0 timestamptz := clock_timestamp(); v_done uuid[] := '{}';$n$);
select pg_temp.p78('payroll_prepare', $a$    v_done := v_done || e.employee_id;$a$, $n$    v_done := v_done || e.employee_id; exit when clock_timestamp() - v_t0 > interval '4 seconds';$n$);
select pg_temp.p78('payroll_prepare_continue', $a$n integer; v_done uuid[] := '{}';$a$, $n$n integer; v_t0 timestamptz := clock_timestamp(); v_done uuid[] := '{}';$n$);
select pg_temp.p78('payroll_prepare_continue', $a$v_done := v_done || e.employee_id;$a$, $n$v_done := v_done || e.employee_id; exit when clock_timestamp() - v_t0 > interval '4 seconds';$n$);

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
