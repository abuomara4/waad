-- 0344: management reports by e-mail carry counts, never staff names (owner's decision 2026-12-24: a company of 1,000 cannot read a
-- list of its absentees). The daily report gives the absent by department against the same weekday last week; the HR page of the
-- weekly to yearly reports gives leave, documents, joiners, leavers and requests as totals. The names stay inside Waad.
create or replace function public.day_att(p_company uuid, p_day date) returns jsonb
language sql stable security definer set search_path = public as $$
  with sh as (select exists(select 1 from public.shifts s where s.company_id = p_company) v),
  hol as (select exists(select 1 from public.holidays where company_id = p_company and day = p_day and branch_ids is null) v),
  p as (select e.department_id d,
      exists(select 1 from public.attendance a where a.employee_id = e.id and a.day = p_day) pin,
      exists(select 1 from public.attendance a where a.employee_id = e.id and a.day = p_day and a.late_min > 0) lt,
      exists(select 1 from public.requests q where q.employee_id = e.id and q.status = 'approved' and q.kind in ('leave','remote') and p_day between q.from_date and q.to_date) lv
    from public.employees e, sh, hol
    where e.company_id = p_company and (e.end_date is null or e.end_date >= p_day) and e.hire_date <= p_day and not e.att_exempt
      and public.rb_ok(e.branch_id) and public.rd_ok(e.id) and not hol.v
      and case when sh.v then public.is_workday(e.id, p_day) else extract(dow from p_day)::int not in (5, 6) end),
  g as (select d, count(*) filter (where not lv) expected, count(*) filter (where not pin and not lv) missing from p group by d)
  select jsonb_build_object('expected', count(*) filter (where not lv), 'present', count(*) filter (where pin), 'late', count(*) filter (where lt),
    'on_leave', count(*) filter (where lv), 'missing', count(*) filter (where not pin and not lv),
    'depts_n', (select count(*) from g where missing > 0),
    'by_dept', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'missing', x.missing, 'expected', x.expected) order by x.missing desc, x.name), '[]')
                  from (select dp.name, g.missing, g.expected from g left join public.departments dp on dp.id = g.d where g.missing > 0 order by g.missing desc, dp.name limit 5) x))
  from p $$;
revoke all on function public.day_att(uuid, date) from public, anon, authenticated;

-- the HR lists of a period as totals (the e-mailed files); the lists with names stay in the interactive report
create or replace function public.report_hr_sum(p_company uuid, p_a date, p_b date) returns jsonb
language sql stable security definer set search_path = public as $$
  with t as (select public.riyadh_today() d),
  e as (select id, department_id, hire_date, end_date from public.employees where company_id = p_company and public.rb_ok(branch_id) and public.rd_ok(id))
  select jsonb_build_object(
    'leave', (select coalesce(jsonb_agg(jsonb_build_object('type', z.a, 'type_en', z.b, 'now', z.now, 'soon', z.soon) order by z.now desc, z.soon desc), '[]')
       from (select coalesce(lt.name_ar, q.sub) a, coalesce(lt.name_en, q.sub) b, count(*) filter (where q.from_date <= t.d) now, count(*) filter (where q.from_date > t.d) soon
               from public.requests q join e on e.id = q.employee_id cross join t left join public.leave_types lt on lt.code = q.sub
              where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.to_date >= t.d and q.from_date <= t.d + 14 group by 1, 2) z),
    'docs', (select coalesce(jsonb_agg(jsonb_build_object('type', z.doc_type, 'expired', z.x, 'd15', z.a, 'd60', z.b) order by z.x desc, z.a desc, z.b desc), '[]')
       from (select dc.doc_type, count(*) filter (where dc.expiry_date < t.d) x, count(*) filter (where dc.expiry_date between t.d and t.d + 14) a, count(*) filter (where dc.expiry_date > t.d + 14) b
               from public.employee_documents dc join e on e.id = dc.employee_id cross join t where e.end_date is null and dc.expiry_date <= t.d + 60 group by 1) z),
    'moves', (select coalesce(jsonb_agg(jsonb_build_object('dept', z.name, 'joined', z.j, 'left', z.l) order by z.j + z.l desc, z.name), '[]')
       from (select dp.name, count(*) filter (where e.hire_date >= p_a and e.hire_date < p_b) j, count(*) filter (where e.end_date >= p_a and e.end_date < p_b) l
               from e left join public.departments dp on dp.id = e.department_id
              where (e.hire_date >= p_a and e.hire_date < p_b) or (e.end_date >= p_a and e.end_date < p_b) group by dp.name order by count(*) desc, dp.name limit 10) z),
    'pending', (select coalesce(jsonb_agg(jsonb_build_object('kind', z.kind, 'n', z.n, 'oldest', z.o) order by z.n desc, z.kind), '[]')
       from (select q.kind, count(*) n, max(t.d - q.created_at::date) o from public.requests q join e on e.id = q.employee_id cross join t
              where q.company_id = p_company and q.status = 'pending' group by 1) z)) $$;
revoke all on function public.report_hr_sum(uuid, date, date) from public, anon, authenticated;

-- the executive daily brief: the month so far against the same days of last month, what waits and since when, the week ahead.
-- the counts follow the recipient's branch and department (waad.rb / waad.rd), like the rest of the report
create or replace function public.day_brief(p_company uuid, p_day date) returns jsonb
language sql stable security definer set search_path = public as $$
  with w as (select date_trunc('month', p_day)::date m0, (date_trunc('month', p_day) - interval '1 month')::date p0, (p_day - interval '1 month')::date p1, public.riyadh_today() t),
  sp as (select 'mtd' k, m0 a, p_day b from w union all select 'mtd_prev', p0, p1 from w),
  od as (select s.party_id, w.t - s.due_date days from public.sales_invoices s, w where s.company_id = p_company and public.rb_ok(s.branch_id) and s.status = 'posted' and s.due_date < w.t and s.total - public.paid_on(s.id) > 0.005),
  e as (select id from public.employees where company_id = p_company and end_date is null and public.rb_ok(branch_id) and public.rd_ok(id)),
  rq as (select q.kind, w.t - q.created_at::date days from public.requests q join e on e.id = q.employee_id, w where q.company_id = p_company and q.status = 'pending'),
  bl as (select b.total - public.paid_on(b.id) rem, b.due_date < w.t late from public.purchase_bills b, w where b.company_id = p_company and public.rb_ok(b.branch_id) and b.status = 'posted' and b.due_date <= w.t + 6),
  dc as (select d.expiry_date < w.t x from public.employee_documents d join e on e.id = d.employee_id, w where d.expiry_date <= w.t + 30)
  select (select jsonb_object_agg(sp.k, jsonb_build_object(
      'sales', (select coalesce(sum(s.total), 0) from public.sales_invoices s where s.company_id = p_company and public.rb_ok(s.branch_id) and s.status = 'posted' and not s.is_opening and s.date between sp.a and sp.b),
      'collected', (select coalesce(sum(p.amount), 0) from public.payments p where p.company_id = p_company and public.rb_ok(p.branch_id) and p.direction = 'in' and p.date between sp.a and sp.b),
      'paid_out', (select coalesce(sum(p.amount), 0) from public.payments p where p.company_id = p_company and public.rb_ok(p.branch_id) and p.direction = 'out' and p.date between sp.a and sp.b))) from sp)
    || jsonb_build_object(
      'pending', (select count(*) from rq), 'pending_by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}') from (select kind, count(*) n from rq group by kind) x), 'pending_oldest', (select max(days) from rq),
      'overdue_oldest', (select max(days) from od), 'overdue_parties', (select count(distinct party_id) from od),
      'next', jsonb_build_object('bills_n', (select count(*) from bl where rem > 0.005 and not late), 'bills', (select coalesce(sum(rem), 0) from bl where rem > 0.005 and not late),
        'bills_late_n', (select count(*) from bl where rem > 0.005 and late), 'bills_late', (select coalesce(sum(rem), 0) from bl where rem > 0.005 and late),
        'docs', (select count(*) from dc where not x), 'docs_expired', (select count(*) from dc where x),
        'leave', (select count(*) from public.requests q join e on e.id = q.employee_id, w where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.from_date between w.t and w.t + 6),
        'holiday', (select jsonb_build_object('name', h.name, 'day', h.day) from public.holidays h, w where h.company_id = p_company and h.branch_ids is null and h.day between w.t and w.t + 6 order by h.day limit 1))) $$;
revoke all on function public.day_brief(uuid, date) from public, anon, authenticated;

-- a recipient of some sections keeps only their part of the brief
create or replace function public.report_day_pick(d jsonb, secs text[]) returns jsonb
language plpgsql immutable set search_path = public as $$
declare a boolean := secs is null or cardinality(secs) = 0 or 'exec' = any(secs); r jsonb; k text; keep text[] := '{}'; nk text[] := '{}'; hr boolean := coalesce('hr' = any(secs), false); fin boolean := coalesce('fin' = any(secs), false); sal boolean := coalesce('sales' = any(secs), false);
begin
  if a then return d; end if;
  if sal then keep := keep || array['sales','sales_n']; end if;
  if sal or fin then keep := keep || array['collected','overdue','overdue_n']; end if;
  if fin then keep := keep || array['paid_out','cash']; nk := nk || array['bills_n','bills','bills_late_n','bills_late']; end if;
  if hr then nk := nk || array['docs','docs_expired','leave','holiday']; end if;
  r := jsonb_build_object('kind', d->'kind', 'day', d->'day', 'today', d->'today', 'workday', d->'workday', 'holiday', d->'holiday', 'modules', d->'modules',
    'att', case when hr then d->'att' end,
    'pending', case when hr or fin then d->'pending' end, 'pending_by_kind', case when hr or fin then d->'pending_by_kind' end, 'pending_oldest', case when hr or fin then d->'pending_oldest' end,
    'overdue_oldest', case when sal or fin then d->'overdue_oldest' end, 'overdue_parties', case when sal or fin then d->'overdue_parties' end,
    'next', case when d ? 'next' then (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(d->'next') where key = any(nk)) end,
    'alerts', case when 'forecast' = any(secs) then d->'alerts' end);
  foreach k in array array['y','y_prev','mtd','mtd_prev'] loop
    continue when k like 'mtd%' and not d ? k;   -- a copy kept before 0344 has no month figures
    r := r || jsonb_build_object(k, (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(coalesce(d->k, '{}')) where key = any(keep)));
  end loop;
  if d ? 'trend' then r := r || jsonb_build_object('trend', (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(d->'trend') where key = 'days' or key = any(secs))); end if;   -- 0345
  if d ? 'df' then r := r || jsonb_build_object('df', (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(d->'df') where key = any(secs))); end if;   -- 0345
  return jsonb_strip_nulls(r);
end $$;

do $p$
declare s text; a int; b int; k text; pr text[]; i int;
begin
  -- day_report: the attendance block becomes day_att, with last week's same weekday beside it; then the brief
  s := pg_get_functiondef('public.day_report(uuid, date)'::regprocedure);
  a := position('    r := r || jsonb_build_object(''att''' in s); b := position('  end if;' || chr(10) || '  begin' in s);
  if a = 0 or b <= a then raise exception '0344: attendance block not found in day_report'; end if;
  execute left(s, a - 1) || '    r := r || jsonb_build_object(''att'', public.day_att(p_company, t) || jsonb_build_object(''prev'', public.day_att(p_company, t - 7) - ''by_dept''));' || chr(10)
    || '  end if;' || chr(10) || '  r := r || public.day_brief(p_company, p_day);' || chr(10) || substr(s, b + length('  end if;' || chr(10)));
  -- owner_report_d: the HR lists (the interactive report shows them) follow the recipient's branch and department: they held the
  -- whole company's names; and their totals, for the e-mailed files
  s := pg_get_functiondef('public.owner_report_d(uuid, date, date, date)'::regprocedure);
  k := ' and public.rb_ok(e.branch_id) and public.rd_ok(e.id)';
  pr := array['where q.company_id = p_company and q.kind = ''leave'' and q.status = ''approved'' and q.to_date >= t and q.from_date <= t + 14',
              'where e.company_id = p_company and e.hire_date >= p_a and e.hire_date < p_b', 'where e.company_id = p_company and e.end_date >= p_a and e.end_date < p_b',
              'where e.company_id = p_company and e.end_date is null and d.expiry_date <= t + 60', 'where q.company_id = p_company and q.status = ''pending'''];
  for i in 1..5 loop
    if position(pr[i] in s) = 0 then raise exception '0344: list % not found in owner_report_d', i; end if;
    s := replace(s, pr[i], pr[i] || k);
  end loop;
  k := '  if public.module_on(p_company, ''finance'') or public.module_on(p_company, ''sales'') then'; a := position(k in s);
  if a = 0 then raise exception '0344: finance block not found in owner_report_d'; end if;
  execute left(s, a - 1) || '  if r ? ''hr'' then r := jsonb_set(r, ''{hr,sum}'', public.report_hr_sum(p_company, p_a, p_b)); end if;' || chr(10) || substr(s, a);
end $p$;

notify pgrst, 'reload schema';
