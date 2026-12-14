-- 0256: fixes from the departments trial (2026-12-14).
-- 1. Legal case numbers had their own prefix «LC» shared with landed costs (0155 next_doc_no(…, 'LC')): one sequence for two kinds of
--    document, so the first case was LC-0002. Cases now count on their own as CASE-NNNN; cases already numbered keep their numbers.
create or replace function public.legal_cases_no() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.no is null or btrim(new.no) = '' then new.no := public.next_doc_no(new.company_id, 'CASE'); end if;
  return new;
end $$;
revoke all on function public.legal_cases_no() from public, anon, authenticated;

-- 2. Stock moves at invoicing (0039, by design: the invoice is the sale; the delivery note records what physically left). The trial
--    delivered 2 of 3 and invoiced 3: the book said 7 while 8 were still on the shelf, with nothing on the screen to say why. The items
--    screen now shows what is physically in the warehouse: book − delivered not yet invoiced + invoiced not yet delivered.
create or replace function public.stock_invoiced_undelivered(p_company uuid) returns table(item_id uuid, qty numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.fin_can(p_company, 'stock'), false) or coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.fin_can(p_company, 'items'), false)
          or coalesce(public.fin_can(p_company, 'purch'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  select l.item_id, sum(greatest(l.invoiced - l.delivered, 0))
    from public.sales_order_lines l join public.sales_orders o on o.id = l.order_id join public.items it on it.id = l.item_id
   where o.company_id = p_company and o.kind = 'order' and o.status in ('open', 'closed') and it.type = 'stock'
   group by l.item_id having sum(greatest(l.invoiced - l.delivered, 0)) > 0;
end $$;
revoke all on function public.stock_invoiced_undelivered(uuid) from public, anon;
grant execute on function public.stock_invoiced_undelivered(uuid) to authenticated;

-- 3. The org chart for someone limited to branches (0136): only staff of their branches (the trial: a manager limited to Jeddah saw
--    two Riyadh employees in the chart, while the data screens and the leave calendar were already limited). Unchanged otherwise (0031).
create or replace function public.org_chart(p_company uuid)
returns table(id uuid, emp_no text, full_name text, full_name_en text, job_title text, job_title_en text, department_id uuid, manager_id uuid, gender text, hire_date date)
language sql stable security definer set search_path = public as $$
  select e.id, e.emp_no, e.full_name, e.full_name_en, e.job_title, e.job_title_en, e.department_id, e.manager_id, e.gender, e.hire_date
    from public.employees e
   where e.company_id = p_company and public.org_can_see(p_company)
     and (e.end_date is null or e.end_date >= (now() at time zone 'Asia/Riyadh')::date)
     and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))
   order by e.emp_no
$$;


-- 4. A branch named «فرع جدة» gave the cost centre «فرع فرع جدة» (0136 adds «فرع » in front): only when the name does not start with it.
--    Unchanged otherwise (0136). Cost centres already named twice are put right.
create or replace function public.branch_save(p_company uuid, p jsonb, p_id uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := p_id; code_ text := upper(btrim(coalesce(p->>'code', ''))); nm text := btrim(coalesce(p->>'name', '')); cc uuid; wh uuid; b public.branches;
begin
  perform public.require_role(p_company, array['owner','admin']);
  if code_ !~ '^[A-Z0-9_-]{1,12}$' then raise exception 'رمز الفرع حروف إنجليزية أو أرقام (حتى 12)'; end if;
  if length(nm) < 2 then raise exception 'اكتب اسم الفرع'; end if;
  if nullif(p->>'manager_id', '') is not null and not exists(select 1 from public.employees where id = (p->>'manager_id')::uuid and company_id = p_company) then raise exception 'مدير الفرع غير موجود'; end if;
  if coalesce((p->>'is_main')::boolean, false) then update public.branches set is_main = false where company_id = p_company and is_main and id is distinct from p_id; end if;
  if id_ is null then
    insert into public.cost_centers(company_id, code, name, name_en) values (p_company, left('BR-' || code_, 12), case when nm ~ '^فرع' then nm else 'فرع ' || nm end, case when coalesce(p->>'name_en', '') ~* '^branch' then p->>'name_en' else nullif('Branch ' || coalesce(nullif(p->>'name_en', ''), code_), 'Branch ') end)
      on conflict (company_id, code) do update set active = true returning cost_centers.id into cc;
    insert into public.warehouses(company_id, code, name, name_en) values (p_company, left('BR-' || code_, 12), case when nm ~ '^مستودع' then nm else 'مستودع ' || nm end, nullif(p->>'name_en', ''))
      on conflict (company_id, code) do update set active = true returning warehouses.id into wh;
    insert into public.branches(company_id, code, name, name_en, city, address, cr_sub, phone, manager_id, cost_center_id, warehouse_id, is_main)
      values (p_company, code_, nm, nullif(btrim(coalesce(p->>'name_en', '')), ''), nullif(btrim(coalesce(p->>'city', '')), ''), nullif(btrim(coalesce(p->>'address', '')), ''),
              nullif(p->>'cr_sub', ''), nullif(p->>'phone', ''), nullif(p->>'manager_id', '')::uuid, cc, wh, coalesce((p->>'is_main')::boolean, false))
      returning branches.id into id_;
    update public.cost_centers set branch_id = id_ where id = cc;
    update public.warehouses set branch_id = id_ where id = wh;
  else
    select * into b from public.branches where id = id_ and company_id = p_company;
    if not found then raise exception 'الفرع غير موجود'; end if;
    update public.branches set name = nm, name_en = nullif(btrim(coalesce(p->>'name_en', '')), ''), city = nullif(btrim(coalesce(p->>'city', '')), ''),
      address = nullif(btrim(coalesce(p->>'address', '')), ''), cr_sub = nullif(p->>'cr_sub', ''), phone = nullif(p->>'phone', ''),
      manager_id = nullif(p->>'manager_id', '')::uuid, is_main = coalesce((p->>'is_main')::boolean, false), active = coalesce((p->>'active')::boolean, true)
     where id = id_;
  end if;
  return id_;
end $$;
update public.cost_centers set name = substr(name, 5) where name like 'فرع فرع %';
update public.cost_centers set name_en = substr(name_en, 8) where name_en ilike 'Branch branch %';
