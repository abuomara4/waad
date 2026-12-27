-- 0389 — a search box in every place (owner, 27 Dec 2026).
--  1. list_find: a screen that shows only its latest rows (300 receipts, 200 cheques …) asks here for the older ones that hold the words typed.
--     It runs as the person himself: the row rules of the table and its column grants decide what is found, and where the owner hides fields of
--     a table (0358) its masked view is read. It answers ids only; the screen then reads those rows by its own question.
--  2. quick_find (Ctrl+K): an invoice or a bill is found by its number in any digits, by the supplier's number and by the party's name.
--  3. quick_find_docs (Ctrl+K): quotes, orders, deliveries, purchase orders, receipts, vouchers, cheques, journal entries, requests, candidates, fixed assets.

create or replace function public.list_find(p_company uuid, p_table text, p_q text) returns uuid[]
language plpgsql stable security invoker set search_path = public as $$
declare w text[] := (public.ar_words(regexp_replace(translate(left(coalesce(p_q, ''), 120), U&'\0660\0661\0662\0663\0664\0665\0666\0667\0668\0669', '0123456789'), '(\d),(?=\d{3})', '\1', 'g')))[1:6];
  rel regclass; own text; fk text := ''; cond text; r record; res uuid[]; nm text;
begin
  if p_company is null or cardinality(w) = 0 or (select max(length(x)) from unnest(w) x) < 2 or length(btrim(coalesce(p_q, ''))) < 2 or coalesce(p_table, '') !~ '^[a-z][a-z0-9_]{1,60}$' then return '{}'; end if;
  select c.oid::regclass into rel from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname = p_table and c.relkind in ('r', 'p') and c.relrowsecurity
    and 2 = (select count(*) from pg_attribute a where a.attrelid = c.oid and a.attname in ('id', 'company_id') and a.atttypid = 'uuid'::regtype and not a.attisdropped);
  if rel is null then return null; end if;   -- not a list of the company's records: the screen says it searched what it holds
  nm := case when to_regclass('public.' || p_table || '_fp') is not null then p_table || '_fp' else p_table end;
  if not has_table_privilege('public.' || quote_ident(nm), 'select') and not has_any_column_privilege('public.' || quote_ident(nm), 'select') then return null; end if;
  -- its own words, numbers and dates; never files, signatures, keys or links
  select string_agg(case when a.atttypid = 'text'::regtype or a.atttypid = 'varchar'::regtype then format('left(t.%I, 600)', a.attname) else format('t.%I', a.attname) end, ', ' order by a.attnum) into own
    from pg_attribute a where a.attrelid = ('public.' || quote_ident(nm))::regclass and a.attnum > 0 and not a.attisdropped
     and a.atttypid in ('text'::regtype, 'varchar'::regtype, 'date'::regtype, 'numeric'::regtype, 'integer'::regtype, 'bigint'::regtype)
     and a.attname !~ '(token|hash|secret|sign|photo|image|logo|password|_key|^key|html|^data$|mime|lat$|lng$|url|link)' and has_column_privilege('public.' || quote_ident(nm), a.attname, 'select');
  if own is null then return null; end if;
  -- the names behind its links: the party, the person, the item, the project, the department, the warehouse
  for r in select a.attname col, f.relname tab from pg_constraint k join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1] join pg_class f on f.oid = k.confrelid
    where k.conrelid = rel and k.contype = 'f' and cardinality(k.conkey) = 1 and f.relnamespace = 'public'::regnamespace and f.relname in ('parties', 'employees', 'items', 'projects', 'departments', 'warehouses')
      and has_column_privilege('public.' || quote_ident(nm), a.attname, 'select')
  loop
    fk := fk || format(' or t.%I in (select n.id from public.%I n where n.company_id = $1 and public.ar_key(concat_ws('' '', %s)) like $2[%%1$s])', r.col, case r.tab when 'employees' then 'employees_fp' else r.tab end,
      case r.tab when 'employees' then 'n.full_name, n.full_name_en, n.emp_no' when 'items' then 'n.code, n.name, n.name_en' when 'projects' then 'n.no, n.name' when 'warehouses' then 'n.code, n.name' else 'n.name, n.name_en' end);
  end loop;
  select string_agg('(public.ar_key(concat_ws('' '', ' || own || ')) like $2[' || i || ']' || replace(fk, '%1$s', i::text) || ')', ' and ') into cond from generate_subscripts(w, 1) i;
  execute format('select array(select t.id from public.%I t where t.company_id = $1 and %s%s limit 60)', nm, cond,
    case when exists(select 1 from pg_attribute a where a.attrelid = rel and a.attname = 'created_at' and not a.attisdropped) then ' order by t.created_at desc' else '' end) into res using p_company, w;
  return res;
end $$;
revoke all on function public.list_find(uuid, text, text) from public, anon;
grant execute on function public.list_find(uuid, text, text) to authenticated;

create or replace function public.quick_find(p_company uuid, p_q text) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare w text[] := public.ar_words(left(p_q, 120)); pp uuid[];
begin
  if length(btrim(coalesce(p_q, ''))) < 2 or cardinality(w) = 0 then return '{}'; end if;
  pp := array(select p.id from public.parties p where p.company_id = p_company and public.ar_key(concat_ws(' ', p.name, p.name_en)) like all (w) limit 50);
  return jsonb_build_object(
    'emp', case when public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp') then coalesce((select jsonb_agg(to_jsonb(x)) from (select e.id, e.full_name, e.emp_no from public.employees_fp e where e.company_id = p_company
              and public.ar_key(concat_ws(' ', e.full_name, e.full_name_en, e.emp_no, e.national_id, e.phone)) like all (w) order by (e.end_date is not null and e.end_date < public.riyadh_today()), e.emp_no limit 6) x), '[]') end,
    'party', coalesce((select jsonb_agg(to_jsonb(x)) from (select p.id, p.name, p.kind from public.parties p where p.company_id = p_company and public.ar_key(concat_ws(' ', p.name, p.name_en, p.vat_no, p.phone, p.cr_no)) like all (w) order by (p.active is false), p.name limit 6) x), '[]'),
    'inv', coalesce((select jsonb_agg(to_jsonb(x)) from (select i.id, i.no, i.date, i.total from public.sales_invoices i where i.company_id = p_company and (public.ar_key(i.no) like all (w) or i.party_id = any (pp)) order by i.date desc, i.no desc limit 5) x), '[]'),
    'bill', coalesce((select jsonb_agg(to_jsonb(x)) from (select i.id, i.no, i.date, i.total from public.purchase_bills i where i.company_id = p_company and (public.ar_key(concat_ws(' ', i.no, i.supplier_ref)) like all (w) or i.party_id = any (pp)) order by i.date desc, i.no desc limit 5) x), '[]'),
    'item', coalesce((select jsonb_agg(to_jsonb(x)) from (select i.id, i.code, i.name from public.items i where i.company_id = p_company and public.ar_key(concat_ws(' ', i.name, i.name_en, i.code, i.barcode)) like all (w) order by i.code limit 5) x), '[]'),
    'lead', coalesce((select jsonb_agg(to_jsonb(x)) from (select l.id, l.no, l.title from public.crm_leads l where l.company_id = p_company and public.ar_key(concat_ws(' ', l.title, l.prospect, l.no)) like all (w) order by l.no desc limit 5) x), '[]'));
end $$;
revoke all on function public.quick_find(uuid, text) from public, anon;
grant execute on function public.quick_find(uuid, text) to authenticated;

create or replace function public.quick_find_docs(p_company uuid, p_q text) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare w text[] := public.ar_words(left(p_q, 120)); pp uuid[]; pe uuid[];
begin
  if length(btrim(coalesce(p_q, ''))) < 2 or cardinality(w) = 0 or p_company is null then return '{}'; end if;
  pp := array(select p.id from public.parties p where p.company_id = p_company and public.ar_key(concat_ws(' ', p.name, p.name_en)) like all (w) limit 50);
  pe := array(select e.id from public.employees_fp e where e.company_id = p_company and public.ar_key(concat_ws(' ', e.full_name, e.full_name_en, e.emp_no)) like all (w) limit 50);
  return jsonb_build_object(
    'so', coalesce((select jsonb_agg(to_jsonb(x)) from (select o.id, o.no, o.kind, o.date, o.total from public.sales_orders o where o.company_id = p_company and (public.ar_key(o.no) like all (w) or o.party_id = any (pp)) order by o.date desc, o.no desc limit 5) x), '[]'),
    'dn', coalesce((select jsonb_agg(to_jsonb(x)) from (select d.id, d.no, d.date from public.delivery_notes d where d.company_id = p_company and public.ar_key(d.no) like all (w) order by d.date desc limit 4) x), '[]'),
    'po', coalesce((select jsonb_agg(to_jsonb(x)) from (select o.id, o.no, o.date, o.total from public.purchase_orders o where o.company_id = p_company and (public.ar_key(o.no) like all (w) or o.party_id = any (pp)) order by o.date desc, o.no desc limit 5) x), '[]'),
    'gr', coalesce((select jsonb_agg(to_jsonb(x)) from (select g.id, g.no, g.date from public.goods_receipts g where g.company_id = p_company and public.ar_key(concat_ws(' ', g.no, g.supplier_doc)) like all (w) order by g.date desc limit 4) x), '[]'),
    'pay', coalesce((select jsonb_agg(to_jsonb(x)) from (select p.id, p.no, p.date, p.amount from public.payments p where p.company_id = p_company and public.ar_key(p.no) like all (w) order by p.date desc limit 4) x), '[]'),
    'chq', coalesce((select jsonb_agg(to_jsonb(x)) from (select c.id, c.no, c.cheque_no, c.amount from public.cheques c where c.company_id = p_company and public.ar_key(concat_ws(' ', c.no, c.cheque_no)) like all (w) order by c.created_at desc limit 4) x), '[]'),
    'je', coalesce((select jsonb_agg(to_jsonb(x)) from (select j.id, j.no, j.date, left(j.memo, 80) memo from public.journal_entries j where j.company_id = p_company and public.ar_key(j.no) like all (w) order by j.date desc limit 4) x), '[]'),
    'req', coalesce((select jsonb_agg(to_jsonb(x)) from (select r.id, r.kind, r.status, (r.created_at at time zone 'Asia/Riyadh')::date date, r.employee_id emp, e.full_name name from public.requests_fp r join public.employees_fp e on e.id = r.employee_id where r.company_id = p_company and r.employee_id = any (pe) order by r.created_at desc limit 5) x), '[]'),
    'cand', coalesce((select jsonb_agg(to_jsonb(x)) from (select c.id, c.full_name, c.opening_id from public.candidates_fp c where c.company_id = p_company and public.ar_key(concat_ws(' ', c.full_name, c.full_name_en, c.phone, c.email)) like all (w) order by c.created_at desc limit 4) x), '[]'),
    'asset', coalesce((select jsonb_agg(to_jsonb(x)) from (select a.id, a.code, a.name from public.fixed_assets a where a.company_id = p_company and public.ar_key(concat_ws(' ', a.code, a.name, a.name_en, a.serial_no)) like all (w) order by a.code limit 4) x), '[]'));
end $$;
revoke all on function public.quick_find_docs(uuid, text) from public, anon;
grant execute on function public.quick_find_docs(uuid, text) to authenticated;
notify pgrst, 'reload schema';
