-- 0169 non-Saudi staff and sponsorship (owner's request): sponsorship status per employee, border number and the occupation on
-- the iqama, sponsorship-transfer follow-up, the company's own renewal costs (iqama / work permit) with their schedule, final exit.
-- Waad does not connect to Muqeem or Qiwa: HR records what happened there, Waad reminds and calculates.

alter table public.employees add column if not exists sponsorship text check (sponsorship is null or sponsorship in ('company','transfer','ajeer','other','family','gcc','exempt')),
  add column if not exists sponsor_name text check (sponsor_name is null or length(sponsor_name) <= 150),
  add column if not exists border_no text check (border_no is null or border_no ~ '^[0-9]{8,12}$'),
  add column if not exists iqama_job text check (iqama_job is null or length(iqama_job) <= 120),
  add column if not exists final_exit text check (final_exit is null or final_exit in ('requested','issued','departed')),
  add column if not exists final_exit_on date;
-- company: renewal costs per year (its own figures — no government fee is assumed) and whether staff on another sponsor count in the Nitaqat estimate
alter table public.companies add column if not exists expat_fees jsonb not null default '{}',
  add column if not exists nit_other_sponsor boolean not null default false;

create or replace function public.expat_settings(p_company uuid, p_fees jsonb, p_nit_other boolean) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v jsonb := '{}';
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  foreach k in array array['iqama','work_permit','insurance','other'] loop
    if nullif(p_fees->>k, '') is not null then
      if (p_fees->>k)::numeric < 0 or (p_fees->>k)::numeric > 1000000 then raise exception 'المبلغ غير صحيح' using errcode = '22023'; end if;
      v := v || jsonb_build_object(k, round((p_fees->>k)::numeric, 2)); end if;
  end loop;
  update public.companies set expat_fees = v, nit_other_sponsor = coalesce(p_nit_other, nit_other_sponsor) where id = p_company;
end $$;

create or replace function public.expat_set(p_emp uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare e public.employees;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود' using errcode = 'P0002'; end if;
  perform public.require_role(e.company_id, array['owner','admin','hr']);
  if e.is_saudi then raise exception 'هذه البيانات لغير السعوديين' using errcode = '22023'; end if;
  if coalesce(p->>'sponsorship', '') in ('other','family') and length(btrim(coalesce(p->>'sponsor_name', ''))) < 3 then raise exception 'اكتب اسم الكفيل' using errcode = '22023'; end if;
  update public.employees set sponsorship = nullif(p->>'sponsorship', ''), sponsor_name = nullif(btrim(coalesce(p->>'sponsor_name', '')), ''),
    border_no = nullif(btrim(coalesce(p->>'border_no', '')), ''), iqama_job = nullif(btrim(coalesce(p->>'iqama_job', '')), ''),
    final_exit = nullif(p->>'final_exit', ''), final_exit_on = nullif(p->>'final_exit_on', '')::date where id = p_emp;
end $$;

-- sponsorship transfer follow-up: the steps are the company's own checklist (default below, editable per transfer)
create table if not exists public.sponsor_transfers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  direction text not null default 'in' check (direction in ('in','out')),          -- in = to our sponsorship, out = away from it
  other_party text check (other_party is null or length(other_party) <= 150),
  steps jsonb not null check (jsonb_typeof(steps) = 'array' and jsonb_array_length(steps) between 1 and 15),   -- [{t, done, on}]
  status text not null default 'open' check (status in ('open','done','cancelled')),
  started_on date not null default current_date, done_on date, note text check (note is null or length(note) <= 500),
  created_at timestamptz not null default now()
);
create index if not exists sponsor_transfers_co on public.sponsor_transfers(company_id, status);
create index if not exists sponsor_transfers_emp on public.sponsor_transfers(employee_id);
alter table public.sponsor_transfers enable row level security;
revoke all on public.sponsor_transfers from anon;
grant select on public.sponsor_transfers to authenticated;
drop policy if exists st_read on public.sponsor_transfers;
create policy st_read on public.sponsor_transfers for select using (public.emp_branch_ok(company_id, employee_id) and (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp')));
create or replace function public.transfer_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; emp uuid := nullif(p->>'employee', '')::uuid; st text := coalesce(p->>'status', 'open'); steps jsonb := p->'steps';
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if not exists(select 1 from public.employees where id = emp and company_id = p_company and not is_saudi) then raise exception 'اختر موظفا غير سعودي' using errcode = 'P0002'; end if;
  if steps is null or jsonb_typeof(steps) <> 'array' or jsonb_array_length(steps) = 0 then raise exception 'أضف خطوات المتابعة' using errcode = '22023'; end if;
  if st = 'done' and exists(select 1 from jsonb_array_elements(steps) x where not coalesce((x->>'done')::boolean, false)) then raise exception 'أكمل كل الخطوات قبل إغلاق النقل' using errcode = '22023'; end if;
  if v is null then
    insert into public.sponsor_transfers(company_id, employee_id, direction, other_party, steps, status, done_on, note)
      values (p_company, emp, coalesce(p->>'direction', 'in'), nullif(btrim(coalesce(p->>'other', '')), ''), steps, st, case when st = 'done' then public.riyadh_today() end, nullif(btrim(coalesce(p->>'note', '')), '')) returning id into v;
  else
    update public.sponsor_transfers set direction = coalesce(p->>'direction', direction), other_party = nullif(btrim(coalesce(p->>'other', '')), ''), steps = p->'steps', status = st,
      done_on = case when st = 'done' then coalesce(done_on, public.riyadh_today()) end, note = nullif(btrim(coalesce(p->>'note', '')), '') where id = v and company_id = p_company;
    if not found then raise exception 'المتابعة غير موجودة' using errcode = 'P0002'; end if;
  end if;
  -- a transfer to our sponsorship that is done puts the employee on the company's sponsorship
  if st = 'done' and coalesce(p->>'direction', 'in') = 'in' then update public.employees set sponsorship = 'company', sponsor_name = null where id = emp; end if;
  if st = 'open' and coalesce(p->>'direction', 'in') = 'in' then update public.employees set sponsorship = 'transfer' where id = emp and coalesce(sponsorship, '') <> 'company'; end if;
  return v;
end $$;

-- the non-Saudi staff view: counts, documents expiring, who is abroad, occupation mismatches, renewal costs in the next 12 months
create or replace function public.expat_overview(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t date := public.riyadh_today(); fees jsonb;
begin
  if not (public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select expat_fees into fees from public.companies where id = p_company;
  return jsonb_build_object(
    'total', (select count(*) from public.employees e where e.company_id = p_company and not e.is_saudi and (e.end_date is null or e.end_date >= t) and public.emp_branch_ok(p_company, e.id)),
    'by_nat', (select coalesce(jsonb_agg(x order by x->>'n' desc), '[]') from (select jsonb_build_object('nat', coalesce(e.nationality, '—'), 'n', count(*)) x from public.employees e
                where e.company_id = p_company and not e.is_saudi and (e.end_date is null or e.end_date >= t) and public.emp_branch_ok(p_company, e.id) group by e.nationality) q),
    'by_sponsor', (select coalesce(jsonb_object_agg(k, n), '{}') from (select coalesce(e.sponsorship, 'unset') k, count(*) n from public.employees e
                    where e.company_id = p_company and not e.is_saudi and (e.end_date is null or e.end_date >= t) and public.emp_branch_ok(p_company, e.id) group by 1) q),
    'docs', (select coalesce(jsonb_agg(jsonb_build_object('emp', e.id, 'name', e.full_name, 'type', d.doc_type, 'no', d.doc_no, 'expiry', d.expiry_date, 'days', d.expiry_date - t) order by d.expiry_date), '[]')
               from public.employee_documents d join public.employees e on e.id = d.employee_id
              where e.company_id = p_company and not e.is_saudi and (e.end_date is null or e.end_date >= t) and public.emp_branch_ok(p_company, e.id)
                and d.doc_type in ('iqama','passport','work_permit') and d.expiry_date is not null and d.expiry_date <= t + 90),
    'abroad', (select coalesce(jsonb_agg(jsonb_build_object('emp', e.id, 'name', e.full_name, 'from', v.travel_on, 'back', v.return_on, 'expires', v.expires_on, 'late', v.return_on < t) order by v.return_on), '[]')
               from public.exit_visas v join public.employees e on e.id = v.employee_id
              where v.company_id = p_company and v.status = 'issued' and v.travel_on <= t and v.returned_on is null and public.emp_branch_ok(p_company, e.id)),
    'mismatch', (select coalesce(jsonb_agg(jsonb_build_object('emp', e.id, 'name', e.full_name, 'job', e.job_title, 'iqama_job', e.iqama_job)), '[]') from public.employees e
                  where e.company_id = p_company and not e.is_saudi and (e.end_date is null or e.end_date >= t) and e.iqama_job is not null and e.job_title is not null
                    and lower(btrim(e.iqama_job)) <> lower(btrim(e.job_title)) and public.emp_branch_ok(p_company, e.id)),
    'leaving', (select coalesce(jsonb_agg(jsonb_build_object('emp', e.id, 'name', e.full_name, 'end', e.end_date, 'exit', e.final_exit, 'exit_on', e.final_exit_on) order by e.end_date), '[]') from public.employees e
                 where e.company_id = p_company and not e.is_saudi and e.end_date is not null and e.end_date >= t - 60 and coalesce(e.final_exit, '') <> 'departed' and coalesce(e.sponsorship, 'company') = 'company'
                   and public.emp_branch_ok(p_company, e.id)),
    'fees', fees,
    'renewals', public.expat_renewals_raw(p_company));
end $$;
-- the renewals due in the next 12 months at the company's own yearly costs (iqama and work permit by their expiry dates)
create or replace function public.expat_renewals_raw(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with f as (select coalesce((expat_fees->>'iqama')::numeric, 0) iq, coalesce((expat_fees->>'work_permit')::numeric, 0) wp, coalesce((expat_fees->>'insurance')::numeric, 0) ins, coalesce((expat_fees->>'other')::numeric, 0) oth
               from public.companies where id = p_company),
       d as (select e.id, max(dd.expiry_date) filter (where dd.doc_type = 'iqama') iq_exp, max(dd.expiry_date) filter (where dd.doc_type = 'work_permit') wp_exp
               from public.employees e left join public.employee_documents dd on dd.employee_id = e.id
              where e.company_id = p_company and not e.is_saudi and (e.end_date is null or e.end_date > public.riyadh_today()) and coalesce(e.sponsorship, 'company') in ('company','transfer') group by e.id),
       r as (select date_trunc('month', greatest(coalesce(d.iq_exp, d.wp_exp, public.riyadh_today()), public.riyadh_today()))::date m, f.iq + f.ins + f.oth + case when d.wp_exp is null then f.wp else 0 end amt from d, f
              where coalesce(d.iq_exp, public.riyadh_today()) <= public.riyadh_today() + 365
             union all
             select date_trunc('month', greatest(d.wp_exp, public.riyadh_today()))::date, f.wp from d, f where d.wp_exp is not null and d.wp_exp <= public.riyadh_today() + 365)
  select jsonb_build_object('total', coalesce(sum(amt), 0), 'people', (select count(*) from d), 'by_month', coalesce((select jsonb_agg(jsonb_build_object('month', m, 'amount', s) order by m) from (select m, sum(amt) s from r group by m) q), '[]'))
    from r
$$;

-- the cash forecast adds the renewals in the weeks they fall due (redefines 0167's pr_cashflow with that one extra line)
create or replace function public.pr_cashflow(p_company uuid, p_weeks int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today(); k int := least(greatest(coalesce(p_weeks, 13), 4), 26); exps jsonb; bal numeric; pay numeric; payday int; other numeric; w jsonb := '[]'; i int;
        ws date; we date; cin numeric; cout numeric; low int; vat_due numeric; ren jsonb;
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  bal := coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                     where l.company_id = p_company and (a.code in ('1110','1120') or a.parent_code in ('1110','1120'))), 0);
  select coalesce(sum(pl.net), 0), coalesce(max(extract(day from r.pay_date))::int, 27) into pay, payday from public.payroll_lines pl join public.payroll_runs r on r.id = pl.run_id
   where r.company_id = p_company and r.id = (select id from public.payroll_runs where company_id = p_company and status in ('approved','paid') order by year desc, month desc limit 1);
  if pay = 0 then pay := coalesce((select sum(basic + housing + transport) from public.employees where company_id = p_company and (end_date is null or end_date >= d)), 0); end if;
  other := coalesce((select sum(amount) from public.payments where company_id = p_company and direction = 'out' and bill_id is null and date > d - 90), 0) / 13.0;
  vat_due := greatest(coalesce((select sum(credit - debit) from public.journal_lines where company_id = p_company and account_code = '2200'), 0)
                    - coalesce((select sum(debit - credit) from public.journal_lines where company_id = p_company and account_code = '1400'), 0), 0);
  ren := public.expat_renewals_raw(p_company)->'by_month';
  select coalesce(jsonb_agg(x), '[]') into exps from public.pr_customers_pay(p_company) c, jsonb_array_elements(c.expected) x;
  for i in 0..k - 1 loop
    ws := d + i * 7; we := ws + 6;
    cin := coalesce((select sum((x->>'rem')::numeric) from jsonb_array_elements(exps) x where greatest((x->>'expected')::date, d) between ws and we), 0)
         + coalesce((select sum((select sum((l->>'qty')::numeric * (l->>'price')::numeric) from jsonb_array_elements(r.lines) l) * 1.15) from public.recurring_invoices r
                      where r.company_id = p_company and r.active and r.next_date between ws and we), 0);
    cout := coalesce((select sum(b.total - public.paid_on(b.id)) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.total - public.paid_on(b.id) > 0.009
                       and greatest(b.due_date, d) between ws and we), 0)
          + coalesce((select sum(principal + profit) from public.facility_instalments where company_id = p_company and paid_on is null and greatest(due, d) between ws and we), 0)
          + case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g)::int = least(payday, extract(day from (date_trunc('month', g) + interval '1 month - 1 day'))::int)) then pay else 0 end
          + case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g) = 28 and extract(month from g)::int % 3 = 1) then vat_due else 0 end
          + coalesce((select sum((x->>'amount')::numeric) from jsonb_array_elements(ren) x where (x->>'month')::date between ws and we
                       or ((x->>'month')::date < d and i = 0)), 0)
          + other;
    bal := bal + cin - cout;
    w := w || jsonb_build_object('week', ws, 'in', round(cin, 2), 'out', round(cout, 2), 'balance', round(bal, 2), 'low', bal < pay);
  end loop;
  select min((x->>'i')::int) into low from (select jsonb_build_object('i', n, 'b', e) x from jsonb_array_elements(w) with ordinality t(e, n) where (e->>'low')::boolean) q;
  return jsonb_build_object('weeks', w, 'payroll', round(pay, 2), 'other_weekly', round(other, 2), 'vat_due', round(vat_due, 2), 'first_low_week', low,
    'opening', round(coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                     where l.company_id = p_company and (a.code in ('1110','1120') or a.parent_code in ('1110','1120'))), 0), 2));
end $$;

-- the owner's weekly digest adds the non-Saudi numbers to its HR page
create or replace function public.expat_digest(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'non_saudi', (select count(*) from public.employees where company_id = p_company and not is_saudi and (end_date is null or end_date >= public.riyadh_today())),
    'iqama_30', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and not e.is_saudi and e.end_date is null
                   and d.doc_type in ('iqama','work_permit') and d.expiry_date between public.riyadh_today() - 365 and public.riyadh_today() + 30),
    'abroad', (select count(*) from public.exit_visas where company_id = p_company and status = 'issued' and travel_on <= public.riyadh_today() and returned_on is null),
    'transfers', (select count(*) from public.sponsor_transfers where company_id = p_company and status = 'open'),
    'renewals_12m', (public.expat_renewals_raw(p_company)->>'total')::numeric)
$$;

revoke all on function public.expat_settings(uuid, jsonb, boolean), public.expat_set(uuid, jsonb), public.transfer_save(uuid, uuid, jsonb), public.expat_overview(uuid) from public, anon;
grant execute on function public.expat_settings(uuid, jsonb, boolean), public.expat_set(uuid, jsonb), public.transfer_save(uuid, uuid, jsonb), public.expat_overview(uuid) to authenticated;
revoke all on function public.expat_renewals_raw(uuid), public.expat_digest(uuid) from public, anon, authenticated;
grant execute on function public.expat_digest(uuid) to service_role;
notify pgrst, 'reload schema';
