-- 0397: paying the VAT of a quarter is not part of the next quarter's VAT. The accountant records the payment with a manual entry (output VAT,
-- input VAT, the bank); the dashboard and the year-end estimate read the two VAT accounts by date, so the amount due for the running quarter was
-- short by all that was paid in it. The VAT return itself (vat_return, built from the documents) was never affected.
-- A settlement: a manual entry (or its reversal) that moves output VAT and a cash or bank account and touches no revenue, customer, supplier or
-- stock account. A sale or a refund written by hand has a revenue line and still counts.
create or replace function public.vat_settlements(p_company uuid) returns setof uuid language sql stable security definer set search_path = public as $$
  select l.entry_id from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where l.company_id = p_company and l.entry_id in (select x.entry_id from public.journal_lines x join public.journal_entries e on e.id = x.entry_id where x.company_id = p_company and x.account_code = '2200' and e.source in ('manual', 'reversal'))
   group by l.entry_id having bool_or(a.parent_code = '1100') and not bool_or(a.type = 'rev' or a.code in ('1200', '2100', '1300')) $$;
revoke all on function public.vat_settlements(uuid) from public, anon, authenticated;
create or replace function pg_temp.p97(p_fn text, p_old text, p_new text) returns void language plpgsql as $$
declare d text; o oid;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;                              -- applied before
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception '0397: % does not hold once: %', p_fn, left(p_old, 140); end if;
  execute replace(d, p_old, p_new);
end $$;
select pg_temp.p97('company_analytics', $a$ and j.date between vp.period_start and vp.period_end)$a$, $n$ and l.entry_id not in (select public.vat_settlements(p_company)) and j.date between vp.period_start and vp.period_end)$n$);
select pg_temp.p97('company_analytics', $a$ and j.date between vn.period_start and public.riyadh_today())$a$, $n$ and l.entry_id not in (select public.vat_settlements(p_company)) and j.date between vn.period_start and public.riyadh_today())$n$);
select pg_temp.p97('company_analytics', $a$where l.company_id = p_company and not public.je_is_opening(j.source, j.reverses) and j.date between p_from and p_to)))$a$, $n$where l.company_id = p_company and not public.je_is_opening(j.source, j.reverses) and l.entry_id not in (select public.vat_settlements(p_company)) and j.date between p_from and p_to)))$n$);
select pg_temp.p97('pr_year_end', $a$l.account_code = '2200' and not public.je_is_opening(e.source, e.reverses) and$a$, $n$l.account_code = '2200' and not public.je_is_opening(e.source, e.reverses) and l.entry_id not in (select public.vat_settlements(p_company)) and$n$);
select pg_temp.p97('pr_year_end', $a$l.account_code = '1400' and not public.je_is_opening(e.source, e.reverses) and$a$, $n$l.account_code = '1400' and not public.je_is_opening(e.source, e.reverses) and l.entry_id not in (select public.vat_settlements(p_company)) and$n$);
notify pgrst, 'reload schema';
