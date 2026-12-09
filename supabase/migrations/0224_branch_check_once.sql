-- 0224: the branch check once per query inside the database functions (load test with 20,000 sales invoices, 2026-12-09).
-- branch_ok / emp_branch_ok called per row cost about half a millisecond each (they look up the user's branch limit every time):
-- the overdue-customers list, the cash-flow and buying forecasts and the reports spent 10-12 s on it. Every call of the shape
--   branch_ok(c, x)  /  emp_branch_ok(c, x)        (c and x a variable or a column)
-- inside a public function becomes
--   (c IN (SELECT public.unscoped_cos()) OR branch_ok(c, x))
-- The set is computed once per query; a user with no branch limit (branch_scope null: owner, admin, HR, finance, or no limit set)
-- passes without the lookup, exactly as branch_ok would answer; a limited user still gets the exact per-row check.
-- Functions that already use unscoped_cos (0220) and the helpers themselves are left alone.

do $$
declare
  f record; d text; nd text; n int := 0;
  re text := '(^|[^a-z0-9_.])(?:public\.)?(emp_)?branch_ok\(([a-z_][a-z0-9_]*(?:\.[a-z_][a-z0-9_]*)?), ([a-z_][a-z0-9_]*(?:\.[a-z_][a-z0-9_]*)?)\)';
begin
  for f in select p.oid, p.proname from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
              and p.prosrc ~ 'branch_ok\(' and p.prosrc !~ 'unscoped_cos'
              and p.proname not in ('branch_ok', 'emp_branch_ok', 'branch_scope', 'unscoped_cos') loop
    d := pg_get_functiondef(f.oid);
    nd := regexp_replace(d, re, '\1(\3 IN (SELECT public.unscoped_cos()) OR public.\2branch_ok(\3, \4))', 'g');
    if nd is distinct from d then execute nd; n := n + 1; end if;
  end loop;
  raise notice 'branch check once: % functions rewritten', n;
end $$;

-- is_closing_entry(x.id) per journal line (the year-end closing entry and its reversal stay out of the profit figures): in the
-- 7 functions that call it, x is the journal_entries row itself, so the same test is written on the row's own columns.
do $$
declare f record; d text; nd text; n int := 0;
begin
  for f in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prosrc ~ 'is_closing_entry\((j|e)\.id\)'
              and p.proname <> 'is_closing_entry' loop
    d := pg_get_functiondef(f.oid);
    nd := regexp_replace(d, '(?:public\.)?is_closing_entry\((j|e)\.id\)',
      '(\1.source = ''closing'' or (\1.source = ''reversal'' and exists(select 1 from public.journal_entries o_cl where o_cl.id = \1.reverses and o_cl.source = ''closing'')))', 'g');
    if nd is distinct from d then execute nd; n := n + 1; end if;
  end loop;
  raise notice 'closing check inline: % functions rewritten', n;
end $$;

-- an_open (the open amount of an invoice or bill in the dashboard aging) subtracted the credit notes TWICE: paid_on already counts
-- them. Corrected to total − paid_on (payments + credit notes), and company_analytics computes it in the query itself instead of a
-- function call per document (20,000 invoices: 1.7 s of the dashboard).
create or replace function public.an_open(p_doc uuid, p_total numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select greatest(0, p_total - public.paid_on(p_doc))
$$;
do $$
declare d text; nd text;
begin
  d := pg_get_functiondef('public.company_analytics(uuid, date, date)'::regprocedure);
  nd := regexp_replace(d, 'public\.an_open\(s\.id, s\.total\)',
    'greatest(0, s.total - coalesce((select sum(pp.amount) from public.payments pp where pp.invoice_id = s.id), 0) - coalesce((select sum(cn.total) from public.credit_notes cn where cn.doc_id = s.id), 0))', 'g');
  nd := regexp_replace(nd, 'public\.an_open\(b\.id, b\.total\)',
    'greatest(0, b.total - coalesce((select sum(pp.amount) from public.payments pp where pp.bill_id = b.id), 0) - coalesce((select sum(cn.total) from public.credit_notes cn where cn.doc_id = b.id), 0))', 'g');
  if nd = d then raise exception 'company_analytics: the aging lines were not found'; end if;
  execute nd;
end $$;
notify pgrst, 'reload schema';
