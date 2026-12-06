-- 0211 — «محاسبك في وعد»: the company needs no outside accountant (owner's decision 2026-12-06: «المحاسبة كلها داخل وعد»).
-- Waad tells a non-accountant what is due and when, what to do this month, and what looks wrong in the books.
-- Deadlines, from the official texts only:
--  * VAT tax period: monthly when annual taxable supplies exceeded SAR 40,000,000 in the previous twelve months, otherwise
--    three months (a quarterly filer may apply for monthly) — VAT Implementing Regulations, article «Tax Period».
--  * VAT return and payment: no later than the last day of the month following the end of the tax period — same
--    Regulations, articles «Payment of Tax» and «Tax Returns» (zatca.gov.sa, Implementing Regulations of the VAT Law, EN PDF).
--  * Zakat return and payment: within 120 days of the end of the zakat (financial) year — Implementing Regulation for Zakat
--    Collection 1445H, Art. 102/1 (uqn.gov.sa/details?p=24722).
--  * Withholding tax: within the first 10 days of the following month — as already cited on #/wht (WHT_SRC, extras2.js).
-- Waad prepares; the company files on ZATCA's portal itself (no government integration).

alter table public.companies add column if not exists vat_period text not null default 'quarterly' check (vat_period in ('quarterly','monthly')),
  add column if not exists fy_end_month int not null default 12 check (fy_end_month between 1 and 12);

create or replace function public.books_settings_set(p_company uuid, p_vat_period text, p_fy_end_month int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'للمالك والمالية فقط' using errcode = '42501'; end if;
  if p_vat_period not in ('quarterly','monthly') then raise exception 'اختر شهريا أو ربع سنوي'; end if;
  if p_fy_end_month is null or p_fy_end_month not between 1 and 12 then raise exception 'اختر شهر نهاية السنة المالية'; end if;
  update public.companies set vat_period = p_vat_period, fy_end_month = p_fy_end_month where id = p_company;
end $$;

-- pure: the VAT period that contains a date, and its due date (last day of the following month)
create or replace function public.vat_period_of(p_day date, p_monthly boolean) returns table(period_start date, period_end date, due date)
language sql immutable as $$
  with s as (select case when p_monthly then date_trunc('month', p_day)::date else date_trunc('quarter', p_day)::date end ps)
  select ps, (ps + (case when p_monthly then interval '1 month' else interval '3 months' end) - interval '1 day')::date,
         (ps + (case when p_monthly then interval '2 months' else interval '4 months' end) - interval '1 day')::date from s
$$;

-- what is due, the nearest first: the VAT return of the last ended period (and the current one), zakat, withholding tax
create or replace function public.filing_calendar_core(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.companies; td date := public.riyadh_today(); v record; fy_end date; out jsonb := '[]'; m boolean;
begin
  select * into c from public.companies where id = p_company;
  m := c.vat_period = 'monthly';
  if coalesce(c.vat_no, '') <> '' then
    -- the last ended period whose return is not yet due-passed, then the running one
    for v in select * from public.vat_period_of((select period_start - 1 from public.vat_period_of(td, m)), m)
             union all select * from public.vat_period_of(td, m) loop
      if v.due >= td then
        out := out || jsonb_build_array(jsonb_build_object('kind', 'vat', 'from', v.period_start, 'to', v.period_end, 'due', v.due,
          'days', v.due - td, 'open', v.period_end >= td));
      end if;
    end loop;
  end if;
  -- zakat: the financial year that ended most recently, due 120 days after it
  fy_end := (make_date(extract(year from td)::int, c.fy_end_month, 1) + interval '1 month' - interval '1 day')::date;
  if fy_end >= td then fy_end := (make_date(extract(year from td)::int - 1, c.fy_end_month, 1) + interval '1 month' - interval '1 day')::date; end if;
  if fy_end + 120 >= td then
    out := out || jsonb_build_array(jsonb_build_object('kind', 'zakat', 'year_end', fy_end, 'due', fy_end + 120, 'days', fy_end + 120 - td));
  end if;
  -- withholding tax withheld last month and not yet remitted: due on the 10th of this month
  if exists(select 1 from public.wht_records w where w.company_id = p_company and w.remitted_at is null and w.date < date_trunc('month', td)::date) then
    out := out || jsonb_build_array(jsonb_build_object('kind', 'wht', 'due', (date_trunc('month', td) + interval '9 days')::date,
      'days', (date_trunc('month', td) + interval '9 days')::date - td,
      'n', (select count(*) from public.wht_records w where w.company_id = p_company and w.remitted_at is null and w.date < date_trunc('month', td)::date)));
  end if;
  return coalesce((select jsonb_agg(x order by (x->>'due')::date) from jsonb_array_elements(out) x), '[]');
end $$;
create or replace function public.filing_calendar(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fin_can(p_company, 'reports') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.filing_calendar_core(p_company);
end $$;

-- what an accountant would point at: counts and accounts only
create or replace function public.books_checks(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); res jsonb := '[]'; n int; amt numeric; r record;
begin
  if not public.fin_can(p_company, 'reports') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- a cash or bank account below zero is impossible in reality: a receipt or payment is missing or posted to the wrong account
  for r in select a.code, a.name, coalesce(sum(l.debit - l.credit), 0) bal from public.accounts a
             left join public.journal_lines l on l.company_id = a.company_id and l.account_code = a.code
            where a.company_id = p_company and a.parent_code = '1100' and not a.is_header group by a.code, a.name having coalesce(sum(l.debit - l.credit), 0) < -0.005 loop
    res := res || jsonb_build_array(jsonb_build_object('k', 'neg_cash', 'code', r.code, 'name', r.name, 'amount', round(r.bal, 2)));
  end loop;
  -- hand-made entries on the VAT accounts in the last three months change the return: worth a second look
  select count(distinct e.id) into n from public.journal_entries e join public.journal_lines l on l.entry_id = e.id
   where e.company_id = p_company and e.source = 'manual' and l.account_code in ('1400','2200') and e.date >= (td - interval '3 months')::date;
  if n > 0 then res := res || jsonb_build_array(jsonb_build_object('k', 'vat_manual', 'n', n)); end if;
  select count(*), coalesce(sum(i.total - public.paid_on(i.id)), 0) into n, amt from public.sales_invoices i
   where i.company_id = p_company and i.status = 'posted' and i.due_date < td - 90 and i.total - public.paid_on(i.id) > 0.005;
  if n > 0 then res := res || jsonb_build_array(jsonb_build_object('k', 'ar_90', 'n', n, 'amount', round(amt, 2))); end if;
  select count(*), coalesce(sum(b.total - public.paid_on(b.id)), 0) into n, amt from public.purchase_bills b
   where b.company_id = p_company and b.status = 'posted' and b.due_date < td - 90 and b.total - public.paid_on(b.id) > 0.005;
  if n > 0 then res := res || jsonb_build_array(jsonb_build_object('k', 'ap_90', 'n', n, 'amount', round(amt, 2))); end if;
  -- books still open two months back while entries exist there
  if exists(select 1 from public.journal_entries e where e.company_id = p_company and e.date < (date_trunc('month', td) - interval '1 month')::date)
     and coalesce((select books_closed_through from public.companies where id = p_company), '1900-01-01') < (date_trunc('month', td) - interval '1 month' - interval '1 day')::date then
    res := res || jsonb_build_array(jsonb_build_object('k', 'open_books', 'through', (select books_closed_through from public.companies where id = p_company),
      'should', (date_trunc('month', td) - interval '1 month' - interval '1 day')::date));
  end if;
  return res;
end $$;

-- e-mail reminders 10 days before a due date, once per company, kind and due date (notify job)
create table if not exists public.filing_reminders (
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('vat','zakat','wht')),
  due date not null,
  sent_at timestamptz not null default now(),
  primary key (company_id, kind, due)
);
alter table public.filing_reminders enable row level security;   -- no policies: the notify job (service role) only
revoke all on public.filing_reminders from anon, authenticated;

-- the job's list: companies with an obligation due within 10 days that were not reminded yet, and the owner's address
create or replace function public.filing_reminders_due() returns table(company_id uuid, name text, email text, kind text, due date, days int)
language plpgsql stable security definer set search_path = public, auth as $$
declare c record; x jsonb;
begin
  for c in select co.id, co.name from public.companies co join public.company_subscriptions s on s.company_id = co.id
            where s.status in ('active','trial') and public.module_on(co.id, 'finance') loop
    for x in select * from jsonb_array_elements(public.filing_calendar_core(c.id)) loop
      if (x->>'days')::int between 0 and 10 and not exists(select 1 from public.filing_reminders r where r.company_id = c.id and r.kind = x->>'kind' and r.due = (x->>'due')::date)
         and not coalesce((x->>'open')::boolean, false) then
        return query select c.id, c.name, (select u.email::text from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id and m.role = 'owner' limit 1),
          x->>'kind', (x->>'due')::date, (x->>'days')::int;
      end if;
    end loop;
  end loop;
end $$;
create or replace function public.filing_reminder_sent(p_company uuid, p_kind text, p_due date) returns void
language sql security definer set search_path = public as $$
  insert into public.filing_reminders(company_id, kind, due) values (p_company, p_kind, p_due) on conflict do nothing
$$;

revoke all on function public.filing_reminders_due(), public.filing_calendar_core(uuid), public.filing_reminder_sent(uuid, text, date) from public, anon, authenticated;
revoke all on function public.books_settings_set(uuid, text, int), public.filing_calendar(uuid), public.books_checks(uuid) from public, anon;
grant execute on function public.books_settings_set(uuid, text, int), public.filing_calendar(uuid), public.books_checks(uuid) to authenticated;
revoke all on function public.vat_period_of(date, boolean) from public, anon;
grant execute on function public.vat_period_of(date, boolean) to authenticated;
notify pgrst, 'reload schema';
