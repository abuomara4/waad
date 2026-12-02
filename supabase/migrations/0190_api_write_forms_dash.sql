-- 0190 — free gaps (batch 4 of 5, 2026-12-03): writing through the API, request forms built by the company, and the dashboard builder.
--  1. API writes: a key the owner/admin allows to write (api_keys.can_write, api_key_write_set) creates customers, suppliers, items,
--     CRM leads and sales orders through api_post(key, action, body) (anon, like api_get). Every write runs AS the key's creator through
--     the system's own functions and checks (sales_doc_save…), counts in the same 1,000 calls/hour, and an external_id makes a retry
--     harmless (api_writes: the same key + action + external_id returns the first result). No updates or deletes through the API.
--  2. Request forms («منشئ الطلبات»): HR designs a request with its own fields (text, long text, number, date, list, yes/no) and its
--     approval route (manager, purchasing, HR, HR manager, finance, general manager); employees submit it from «طلب جديد» as kind
--     'custom' and it goes through the usual approvals. Trigger requests_custom_form checks the answers against the form and sets the route.
--  3. Dashboard builder («لوحاتي»): each person composes boards from ready measures (dash_metric: sales, collections, purchases,
--     receivables, cash, headcount, leave today, open tickets, top customers/items…). Every measure checks the person's own permission;
--     a board shared with the company shows each viewer only the measures they may see.

-- ================= 1. API writes =================
alter table public.api_keys add column if not exists can_write boolean not null default false;
grant select (can_write) on public.api_keys to authenticated;
create table if not exists public.api_writes (
  key_id uuid not null references public.api_keys(id) on delete cascade,
  action text not null, ext_id text not null check (length(ext_id) between 1 and 100),
  result jsonb not null, at timestamptz not null default now(),
  primary key (key_id, action, ext_id)
);
alter table public.api_writes enable row level security;
revoke all on public.api_writes from public, anon, authenticated;

create or replace function public.api_key_write_set(p_id uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare k public.api_keys;
begin
  select * into k from public.api_keys where id = p_id;
  if not found or not public.has_role(k.company_id, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k.revoked_at is not null then raise exception 'المفتاح ملغى'; end if;
  update public.api_keys set can_write = coalesce(p_on, false) where id = p_id;
end $$;

create or replace function public.api_post(p_key text, p_action text, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k public.api_keys; c uuid; need text; md text; n int; res jsonb; ext text := nullif(btrim(coalesce(p_body->>'external_id', '')), ''); rid uuid; prev text;
  b jsonb := coalesce(p_body, '{}'); pid uuid;
begin
  select * into k from public.api_keys where key_hash = encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex');
  if not found or k.revoked_at is not null or (k.expires_at is not null and k.expires_at <= now()) then raise exception 'مفتاح الربط غير صالح' using errcode = '28000'; end if;
  if not k.can_write then raise exception 'المفتاح للقراءة فقط' using errcode = '42501'; end if;
  c := k.company_id;
  need := case p_action when 'customers' then 'sales' when 'leads' then 'sales' when 'sales_orders' then 'sales' when 'suppliers' then 'purch' when 'items' then 'stock' end;
  if need is null then raise exception 'العملية غير معروفة: %', p_action using errcode = '22023'; end if;
  if not need = any(k.scopes) then raise exception 'المفتاح لا يملك صلاحية «%»', need using errcode = '42501'; end if;
  md := need;
  if not public.module_on(c, md) or not exists(select 1 from public.company_subscriptions s where s.company_id = c and s.status in ('active','trial')) then
    raise exception 'الاشتراك أو القسم غير مفعّل' using errcode = '42501'; end if;
  -- the key works only while the person who made it is still owner/admin of the company
  if not exists(select 1 from public.members m where m.company_id = c and m.user_id = k.created_by and m.role in ('owner','admin')) then raise exception 'صاحب المفتاح لم يعد مديرا للمنشأة' using errcode = '42501'; end if;
  insert into public.api_usage(key_id, hour, n) values (k.id, date_trunc('hour', now()), 1)
  on conflict (key_id, hour) do update set n = api_usage.n + 1 returning api_usage.n into n;
  if n > 1000 then raise exception 'تجاوزت 1000 طلب في الساعة' using errcode = '53400'; end if;
  update public.api_keys set last_used_at = now(), uses = uses + 1 where id = k.id;
  if ext is not null then
    select result into res from public.api_writes where key_id = k.id and action = p_action and ext_id = ext;
    if found then return res || jsonb_build_object('repeated', true); end if;
  end if;
  prev := current_setting('request.jwt.claim.sub', true);
  perform set_config('request.jwt.claim.sub', k.created_by::text, true);   -- act as the key's maker: every check of the system applies
  if p_action in ('customers','suppliers') then
    if length(btrim(coalesce(b->>'name', ''))) < 2 then raise exception 'الاسم مطلوب'; end if;
    insert into public.parties(company_id, kind, name, name_en, vat_no, cr_no, phone, email, city)
    values (c, case p_action when 'customers' then 'customer' else 'supplier' end, left(btrim(b->>'name'), 200), nullif(left(btrim(coalesce(b->>'name_en', '')), 200), ''),
            nullif(btrim(coalesce(b->>'vat_no', '')), ''), nullif(btrim(coalesce(b->>'cr_no', '')), ''), nullif(btrim(coalesce(b->>'phone', '')), ''), nullif(lower(btrim(coalesce(b->>'email', ''))), ''), nullif(btrim(coalesce(b->>'city', '')), ''))
    returning id into rid;
    res := jsonb_build_object('id', rid);
  elsif p_action = 'items' then
    if length(btrim(coalesce(b->>'code', ''))) < 1 or length(btrim(coalesce(b->>'name', ''))) < 2 then raise exception 'الرمز والاسم مطلوبان'; end if;
    insert into public.items(company_id, code, name, name_en, type, sale_price, barcode)
    values (c, left(btrim(b->>'code'), 40), left(btrim(b->>'name'), 200), nullif(left(btrim(coalesce(b->>'name_en', '')), 200), ''), case when b->>'type' = 'service' then 'service' else 'stock' end,
            nullif(b->>'sale_price', '')::numeric, nullif(btrim(coalesce(b->>'barcode', '')), ''))
    returning id into rid;
    res := jsonb_build_object('id', rid);
  elsif p_action = 'leads' then
    insert into public.crm_leads(company_id, title, prospect, contact_name, phone, email, source, value, note, owner_id)
    values (c, left(coalesce(nullif(btrim(b->>'title'), ''), 'فرصة من الربط البرمجي'), 200), nullif(left(btrim(coalesce(b->>'company', b->>'name', '')), 200), ''), nullif(left(btrim(coalesce(b->>'contact_name', b->>'name', '')), 120), ''),
            b->>'phone', b->>'email', case when b->>'source' in ('website','referral','call','social','exhibition','campaign','other') then b->>'source' else 'website' end,
            nullif(b->>'value', '')::numeric, nullif(left(btrim(coalesce(b->>'note', '')), 2000), ''), k.created_by)
    returning id into rid;
    res := jsonb_build_object('id', rid, 'no', (select no from public.crm_leads where id = rid));
  else   -- sales_orders: {customer, date?, note?, lines:[{item, qty, price, disc?, vat?}]}
    pid := nullif(b->>'customer', '')::uuid;
    rid := public.sales_doc_save(c, jsonb_build_object('kind', 'order', 'party', pid, 'date', coalesce(b->>'date', current_date::text), 'note', b->>'note', 'lines', coalesce(b->'lines', '[]')));
    res := jsonb_build_object('id', rid, 'no', (select no from public.sales_orders where id = rid), 'total', (select total from public.sales_orders where id = rid));
  end if;
  perform set_config('request.jwt.claim.sub', coalesce(prev, ''), true);
  if ext is not null then insert into public.api_writes(key_id, action, ext_id, result) values (k.id, p_action, ext, res); end if;
  return res;
end $$;

-- ================= 2. request forms =================
alter table public.requests drop constraint if exists requests_kind_check;
alter table public.requests add constraint requests_kind_check check (kind in ('leave','permit','cert','advance','resign','settle','expense','update','punch','ticket','visa','purchase','trip','overtime','remote','move','custom'));
create table if not exists public.request_forms (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 3 and 80), name_en text check (name_en is null or length(name_en) <= 80),
  description text check (description is null or length(description) <= 500),
  fields jsonb not null check (jsonb_typeof(fields) = 'array' and jsonb_array_length(fields) between 1 and 20),
  route text[] not null check (route <@ array['m','b','p','h','f','g'] and cardinality(route) between 1 and 6),
  active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists request_forms_company_id_fk on public.request_forms(company_id);
alter table public.request_forms enable row level security;
drop policy if exists rf_read on public.request_forms;
create policy rf_read on public.request_forms for select using (public.is_member(company_id));
drop policy if exists rf_write on public.request_forms;
create policy rf_write on public.request_forms for all using (public.has_role(company_id, array['owner','admin','hr'])) with check (public.has_role(company_id, array['owner','admin','hr']));
revoke all on public.request_forms from anon;
grant select, insert, update, delete on public.request_forms to authenticated;
-- the form's fields: [{key, label, label_en?, type: text|textarea|number|date|select|yesno, options?: [..], required?}]
create or replace function public.request_form_check() returns trigger language plpgsql set search_path = public as $$
declare f jsonb; keys text[] := '{}';
begin
  for f in select * from jsonb_array_elements(new.fields) loop
    if coalesce(f->>'key', '') !~ '^[a-z][a-z0-9_]{0,29}$' then raise exception 'رمز الحقل حروف إنجليزية صغيرة وأرقام'; end if;
    if f->>'key' = any(keys) then raise exception 'رمز الحقل مكرر: %', f->>'key'; end if;
    keys := keys || (f->>'key');
    if length(btrim(coalesce(f->>'label', ''))) < 2 then raise exception 'اسم الحقل مطلوب'; end if;
    if coalesce(f->>'type', '') not in ('text','textarea','number','date','select','yesno') then raise exception 'نوع حقل غير معروف'; end if;
    if f->>'type' = 'select' and (jsonb_typeof(f->'options') <> 'array' or jsonb_array_length(f->'options') < 2) then raise exception 'القائمة تحتاج خيارين على الأقل'; end if;
  end loop;
  return new;
end $$;
drop trigger if exists request_form_check on public.request_forms;
create trigger request_form_check before insert or update on public.request_forms for each row execute function public.request_form_check();
-- a submitted custom request: the answers are checked against the form, and the route is the form's
create or replace function public.requests_custom_form() returns trigger language plpgsql security definer set search_path = public as $$
declare rf public.request_forms; f jsonb; v jsonb := coalesce(new.payload->'v', '{}'); out jsonb := '{}'; x text; e public.employees; rt text[]; hm uuid;
begin
  if new.kind <> 'custom' then return new; end if;
  select * into rf from public.request_forms where id = nullif(new.payload->>'form', '')::uuid and company_id = new.company_id;
  if not found or not rf.active then raise exception 'نموذج الطلب غير متاح'; end if;
  for f in select * from jsonb_array_elements(rf.fields) loop
    x := btrim(coalesce(v->>(f->>'key'), ''));
    if x = '' then
      if coalesce((f->>'required')::boolean, false) then raise exception 'الحقل «%» مطلوب', f->>'label'; end if;
      continue;
    end if;
    if f->>'type' = 'number' and x !~ '^-?[0-9]+(\.[0-9]+)?$' then raise exception 'الحقل «%» رقم', f->>'label'; end if;
    if f->>'type' = 'date' and x !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'الحقل «%» تاريخ', f->>'label'; end if;
    if f->>'type' = 'select' and not (f->'options' ? x) then raise exception 'اختر من قائمة «%»', f->>'label'; end if;
    if f->>'type' = 'yesno' and x not in ('yes','no') then raise exception 'الحقل «%» نعم أو لا', f->>'label'; end if;
    out := out || jsonb_build_object(f->>'key', left(x, case f->>'type' when 'textarea' then 2000 else 300 end));
  end loop;
  new.payload := jsonb_build_object('form', rf.id, 'title', rf.name, 'title_en', rf.name_en, 'v', out);
  new.sub := left(rf.name, 80);
  select * into e from public.employees where id = new.employee_id;
  rt := rf.route;
  if e.manager_id is null then rt := array_remove(rt, 'm'); end if;
  select hr_manager into hm from public.companies where id = new.company_id;
  if hm is null then rt := array_remove(rt, 'h'); end if;
  if cardinality(rt) = 0 then rt := array['p']; end if;
  new.route := rt; new.step := 0;
  return new;
end $$;
drop trigger if exists a0_requests_custom_form on public.requests;
create trigger a0_requests_custom_form before insert on public.requests for each row execute function public.requests_custom_form();

-- ================= 3. dashboard builder =================
create table if not exists public.dash_boards (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null default auth.uid(),
  name text not null check (length(btrim(name)) between 2 and 60),
  widgets jsonb not null default '[]' check (jsonb_typeof(widgets) = 'array' and jsonb_array_length(widgets) <= 24),
  shared boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists dash_boards_company_id_fk on public.dash_boards(company_id, user_id);
alter table public.dash_boards enable row level security;
drop policy if exists db_read on public.dash_boards;
create policy db_read on public.dash_boards for select using (public.is_member(company_id) and (user_id = (select auth.uid()) or shared));
drop policy if exists db_write on public.dash_boards;
create policy db_write on public.dash_boards for all using (user_id = (select auth.uid()) and public.is_member(company_id))
  with check (user_id = (select auth.uid()) and public.is_member(company_id) and (not shared or public.has_role(company_id, array['owner','admin','hr','finance'])));
revoke all on public.dash_boards from anon;
grant select, insert, update, delete on public.dash_boards to authenticated;

-- one measure for one period: {value} or {rows:[{label, value}]}; null when the person may not see it
create or replace function public.dash_metric(p_company uuid, p_metric text, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := coalesce(p_from, date_trunc('month', current_date)::date); t date := coalesce(p_to, current_date); v numeric; r jsonb;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t < f or t - f > 1100 then raise exception 'الفترة غير صحيحة'; end if;
  if p_metric in ('sales','sales_by_month','top_customers','top_items','receivables','overdue') and not public.fin_can(p_company, 'sales') then return null; end if;
  if p_metric in ('purchases','payables') and not public.fin_can(p_company, 'purch') then return null; end if;
  if p_metric in ('collections','payments_out','cash','expenses') and not public.fin_can(p_company, 'je') then return null; end if;
  if p_metric in ('headcount','headcount_by_dept','on_leave_today','new_hires') and not (public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp')) then return null; end if;
  if p_metric in ('stock_value','low_stock') and not public.fin_can(p_company, 'stock') then return null; end if;
  if p_metric = 'open_tickets' and not public.fin_can(p_company, 'sales') then return null; end if;
  case p_metric
  when 'sales' then select coalesce(sum(subtotal), 0) into v from public.sales_invoices where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'purchases' then select coalesce(sum(subtotal), 0) into v from public.purchase_bills where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'collections' then select coalesce(sum(amount), 0) into v from public.payments where company_id = p_company and direction = 'in' and date between f and t;
  when 'payments_out' then select coalesce(sum(amount), 0) into v from public.payments where company_id = p_company and direction = 'out' and date between f and t;
  when 'receivables' then select coalesce(sum(l.debit - l.credit), 0) into v from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code = '1200';
  when 'payables' then select coalesce(sum(l.credit - l.debit), 0) into v from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code = '2100';
  when 'cash' then select coalesce(sum(l.debit - l.credit), 0) into v from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code in ('1110','1120');
  when 'expenses' then select coalesce(sum(l.debit - l.credit), 0) into v from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code like '5%' and j.date between f and t;
  when 'overdue' then select count(*) into v from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.due_date < current_date and s.total > coalesce((select sum(y.amount) from public.payments y where y.invoice_id = s.id), 0) and public.branch_ok(s.company_id, s.branch_id);
  when 'headcount' then select count(*) into v from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= current_date) and public.emp_branch_ok(p_company, e.id);
  when 'new_hires' then select count(*) into v from public.employees e where e.company_id = p_company and e.hire_date between f and t and public.emp_branch_ok(p_company, e.id);
  when 'on_leave_today' then select count(distinct q.employee_id) into v from public.requests q where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and current_date between q.from_date and q.to_date and public.emp_branch_ok(p_company, q.employee_id);
  when 'stock_value' then select coalesce(sum(value), 0) into v from public.stock_moves where company_id = p_company;
  when 'low_stock' then select count(*) into v from public.items i where i.company_id = p_company and i.type = 'stock' and i.active and i.reorder_level > 0 and (public.stock_state(i.id)).qty <= i.reorder_level;
  when 'open_tickets' then select count(*) into v from public.service_tickets where company_id = p_company and status not in ('resolved','closed');
  when 'sales_by_month' then
    select coalesce(jsonb_agg(jsonb_build_object('label', m, 'value', s) order by m), '[]') into r from (
      select to_char(date, 'YYYY-MM') m, sum(subtotal) s from public.sales_invoices
       where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id) group by 1) x;
  when 'top_customers' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', s) order by s desc), '[]') into r from (
      select p.name n, sum(i.subtotal) s from public.sales_invoices i join public.parties p on p.id = i.party_id
       where i.company_id = p_company and i.status <> 'void' and i.date between f and t and public.branch_ok(i.company_id, i.branch_id) group by 1 order by 2 desc limit 8) x;
  when 'top_items' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', s) order by s desc), '[]') into r from (
      select it.name n, sum(l.amount) s from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id join public.items it on it.id = l.item_id
       where i.company_id = p_company and i.status <> 'void' and i.date between f and t and public.branch_ok(i.company_id, i.branch_id) group by 1 order by 2 desc limit 8) x;
  when 'headcount_by_dept' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', c) order by c desc), '[]') into r from (
      select coalesce(d.name, '—') n, count(*) c from public.employees e left join public.departments d on d.id = e.department_id
       where e.company_id = p_company and (e.end_date is null or e.end_date >= current_date) and public.emp_branch_ok(p_company, e.id) group by 1) x;
  else raise exception 'مقياس غير معروف: %', p_metric;
  end case;
  return case when r is not null then jsonb_build_object('rows', r) else jsonb_build_object('value', v) end;
end $$;

revoke all on function public.request_form_check(), public.requests_custom_form() from public, anon, authenticated;
revoke all on function public.api_key_write_set(uuid, boolean), public.dash_metric(uuid, text, date, date) from public, anon;
grant execute on function public.api_key_write_set(uuid, boolean), public.dash_metric(uuid, text, date, date) to authenticated;
revoke all on function public.api_post(text, text, jsonb) from public;
grant execute on function public.api_post(text, text, jsonb) to anon, authenticated;
notify pgrst, 'reload schema';
