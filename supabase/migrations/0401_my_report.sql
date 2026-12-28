-- 0401: the report (#/report: my_report, and the owner's report by e-mail built by the same functions) was cut at the 8-second limit for the HR person of a
-- company with 802 people. Same figures, same readers. Two causes: the branch and department filters (rb_ok, rd_ok) were called as functions for every
-- attendance day, invoice and payment read, a dozen times over, even when no filter was chosen; and the stock forecast (pr_stock), asked for several times in one
-- report, went through the stock moves four times for each item.
-- 1. rb_ok reads one setting and no table: without a search_path of its own it is written into the question. Nobody new may call it.
create or replace function public.rb_ok(p_branch uuid) returns boolean language sql stable as $$
  select coalesce(current_setting('waad.rb', true), '') = '' or p_branch = nullif(current_setting('waad.rb', true), '')::uuid $$;
-- 2. rd_ok asked for one employee at a time: the setting is now read once per question, and with a department chosen its people are read once as a set
create or replace function public.rd_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select e.id from public.employees e where e.department_id = nullif(current_setting('waad.rd', true), '')::uuid $$;
revoke all on function public.rd_ids() from public, anon, authenticated;   -- its callers are definer functions
do $$
declare f record; d text; n int := 0;
begin
  for f in select p.oid, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname <> 'rd_ok' and p.prosrc ~ 'public\.rd_ok\([a-z_.]+\)' loop
    d := pg_get_functiondef(f.oid);
    execute regexp_replace(d, 'public\.rd_ok\(([a-z_.]+)\)', '((select coalesce(current_setting(''waad.rd'', true), '''') = '''') or coalesce(\1 in (select public.rd_ids()), false))', 'g');
    n := n + 1;
  end loop;
  if n = 0 and not exists(select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'period_stats' and p.prosrc ~ 'rd_ids') then raise exception '0401: no reader of rd_ok found'; end if;
end $$;
-- 3. pr_stock: one pass over the moves of the company's items
do $$
declare d text; a int; b int; k1 text := 'with s as (select i.id, i.code, i.name, i.unit,'; k2 text := 'select s.id, s.code, s.name, s.unit, s.oh,';
begin
  select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'pr_stock';
  if position('with mv as (' in d) > 0 then return; end if;
  a := position(k1 in d); b := position(k2 in d);
  if a = 0 or b < a then raise exception '0401: pr_stock changed'; end if;
  execute left(d, a - 1) || $p$with mv as (select m.item_id iid, sum(m.qty) oh, sum(m.value) val, -sum(m.qty) filter (where m.source in ('sale','return','production') and m.qty < 0 and m.date > d - 90) pd,
                     max(m.date) filter (where m.source = 'sale') ls
                from public.stock_moves m
               where m.item_id in (select x.id from public.items x where x.company_id = p_company and x.type = 'stock' and x.active) and (sc is null or coalesce(m.warehouse_id = any(wh), false)) group by 1),
  s as (select i.id, i.code, i.name, i.unit, coalesce(mv.oh, 0) oh, coalesce(mv.val, 0) val, coalesce(mv.pd, 0) / 90.0 pd, mv.ls
          from public.items i left join mv on mv.iid = i.id where i.company_id = p_company and i.type = 'stock' and i.active)
  $p$ || substr(d, b);
end $$;
