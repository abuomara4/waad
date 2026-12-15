-- 0270 — review round 2, platform area.
--  1. a file's size is the size of the file itself, never the number the browser sends (quota, per-file limit, the 92% guard)
--  2. the company export (owner and Waad team) never carries passwords, signing secrets or live private links
--  3. the Waad team's export carries the attachments kept in Storage, inside the owner's one-time approval (WAD-27)
--  4. purchase-price forecasts need the purchasing permission and follow the branch limits; the other stock and sales forecasts too
--  5. Rasheed's unanswered questions are deleted after 90 days by the scheduled job, whatever happens in the company
--  6. law firm applications: confirmed by a link e-mailed to the applicant; unconfirmed ones expire, count toward nothing and reserve
--     nothing, so a flood of fake applications cannot close the door to real firms (WAD-87)

/* ======================= 1. real file sizes ======================= */
-- the largest file each attachment table takes (bytes) — the same table as FILE_TABLES in supabase/functions/_shared/files.ts
create or replace function public.file_max_bytes(p_table text) returns bigint language sql immutable set search_path = public as $$
  select case p_table when 'candidate_files' then 3145728 when 'mail_applications' then 3145728
                      when 'gov_docs' then 15728640 when 'law_firm_files' then 15728640 else 5242880 end::bigint
$$;
-- a stored object's real size, from Storage's own record (Supabase only; the test database has no storage schema)
create or replace function public.file_stored_size(p_path text) returns bigint language plpgsql stable security definer set search_path = public as $$
declare n bigint;
begin
  if p_path is null or to_regclass('storage.objects') is null then return null; end if;
  execute 'select (metadata->>''size'')::bigint from storage.objects where bucket_id = ''files'' and name = $1' into n using p_path;
  return n;
exception when others then return null;
end $$;
-- every insert or change of a file: size := the bytes of the base64 data (or, when the files function moves it to Storage, the
-- object's size there); a row without data keeps the size it had; a file over the
-- table's limit is refused, so nothing too large to move stays in the database for ever
create or replace function public.file_size_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare mx bigint := public.file_max_bytes(tg_table_name);
begin
  if new.data is not null then
    new.size := (length(new.data)::bigint * 3 + 3) / 4;
    if new.size > mx * 105 / 100 then
      raise exception 'الملف أكبر من الحد المسموح (% ميجابايت)', mx / 1048576 using errcode = '22023'; end if;
  elsif tg_op = 'INSERT' then
    null;   -- no file in the row (its place is cleared by zz_file_path_guard): nothing stored, the number only counts against the company
  elsif coalesce(current_setting('waad.file_move', true), '') = '1' and new.path is not null then
    new.size := coalesce(public.file_stored_size(new.path), old.size);
  else
    new.size := old.size;
  end if;
  return new;
end $$;
revoke all on function public.file_max_bytes(text), public.file_stored_size(text), public.file_size_guard() from public, anon, authenticated;

-- the allowance check also runs when a file's data is replaced (only the growth counts)
create or replace function public.files_quota_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare q int; lim int; add bigint := coalesce(new.size, 0);
begin
  if tg_op = 'UPDATE' then
    if new.data is null then return new; end if;
    add := coalesce(new.size, 0) - coalesce(old.size, 0);
    if add <= 0 then return new; end if;
  end if;
  -- the whole database first: a full plan stops every customer, so new files stop at 92%
  select db_limit_mb into lim from public.platform_settings limit 1;
  if pg_database_size(current_database()) + add > coalesce(lim, 500)::bigint * 1048576 * 92 / 100 then
    raise exception 'مساحة النظام ممتلئة مؤقتا ولا تُقبل ملفات جديدة الآن. تواصل مع وعد' using errcode = '53100'; end if;
  select max_file_mb into q from public.company_subscriptions where company_id = new.company_id;
  if q is not null and public.company_files_bytes(new.company_id) + add > q::bigint * 1048576 then
    raise exception 'وصلت منشأتك إلى حد مساحة الملفات (% ميجابايت). احذف ملفات لا تحتاجها أو تواصل مع وعد', q; end if;
  return new;
end $$;
revoke all on function public.files_quota_guard() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array public.file_tables() loop
    if to_regclass('public.' || t) is null then continue; end if;
    -- sizes written before this migration are corrected from the data still in the database (the rows' own triggers stay quiet)
    execute format('alter table public.%I disable trigger user', t);
    execute format('update public.%I set size = (length(data)::bigint * 3 + 3) / 4 where data is not null and size is distinct from (length(data)::bigint * 3 + 3) / 4', t);
    execute format('alter table public.%I enable trigger user', t);
    -- «aa_» runs before files_quota and the other checks (triggers fire in name order)
    execute format('drop trigger if exists aa_file_size on public.%I', t);
    execute format('create trigger aa_file_size before insert or update of data, size, path on public.%I for each row execute function public.file_size_guard()', t);
    execute format('drop trigger if exists files_quota on public.%I', t);
    execute format('create trigger files_quota before insert or update of data on public.%I for each row execute function public.files_quota_guard()', t);
  end loop;
end $$;

/* ======================= 2 + 3. the company export ======================= */
-- links the Waad team may use to fetch a company's stored files, made by its export and valid for two hours (hash of the key only)
create table if not exists public.export_file_grants (
  token_hash text primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  by_user uuid not null,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists export_file_grants_co on public.export_file_grants(company_id);
alter table public.export_file_grants enable row level security;
revoke all on public.export_file_grants from public, anon, authenticated;

-- columns that are keys rather than data: a mailbox password, a signing secret, a live private link or invitation, a device or PIN hash
create or replace function public.export_secret_col(p_table text, p_col text) returns boolean language sql immutable set search_path = public as $$
  select p_col ~ '^(secret|token|key_hash|private_pem|private_key|nonce|chat_key|shop_key|att_device_hash)$' or p_col ~ '_token$' or p_col ~ '^csid_'
      or (p_table = 'kiosk_pins' and p_col = 'hash') or (p_table = 'invites' and p_col = 'code')
$$;
-- the same keys inside JSON (the audit log keeps whole rows, a queued e-mail its link): removed at any depth
create or replace function public.export_scrub(j jsonb, p_table text default '') returns jsonb language plpgsql immutable set search_path = public as $$
declare r jsonb;
begin
  if j is null or jsonb_typeof(j) not in ('object', 'array') then return j; end if;
  if coalesce(p_table, '') not in ('invites', 'kiosk_pins')
     and j::text !~ '"(secret|token|[a-z_]+_token|key_hash|private_pem|private_key|nonce|chat_key|shop_key|att_device_hash|csid_[a-z_]+)":' then return j; end if;
  if jsonb_typeof(j) = 'object' then
    select coalesce(jsonb_object_agg(e.key, public.export_scrub(e.value, p_table)), '{}') into r from jsonb_each(j) e
     where not public.export_secret_col(coalesce(p_table, ''), e.key);
  else
    select coalesce(jsonb_agg(public.export_scrub(e.value, p_table) order by e.n), '[]') into r from jsonb_array_elements(j) with ordinality e(value, n);
  end if;
  return r;
end $$;
revoke all on function public.export_secret_col(text, text), public.export_scrub(jsonb, text) from public, anon, authenticated;

create or replace function public.company_export_data(p_company uuid, p_files boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  f jsonb := jsonb_build_object('companies', format('id = %L', p_company));   -- table → where clause
  skip text[] := array['client_errors', 'doc_sequences', 'platform_admins', 'platform_settings', 'zatca_secrets', 'zatca_unit_secrets', 'portal_links', 'company_exports_log', 'company_deletions',
                       'recruit_mailbox_secrets', 'support_mailbox_secrets', 'export_file_grants', 'mail_outbox', 'file_trash', 'file_sweep_key'];
  t record; fk record; pass int; added boolean; res jsonb := '{}'; rows jsonb; strip text[]; n int := 0; tot int := 0;
begin
  for t in select c.relname from pg_class c join pg_attribute a on a.attrelid = c.oid
            where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attname = 'company_id' and not a.attisdropped
              and c.relname <> all(skip) loop
    f := f || jsonb_build_object(t.relname, format('company_id = %L', p_company));
  end loop;
  for pass in 1..4 loop
    added := false;
    for fk in select distinct on (c.relname) c.relname child, a.attname col, p.relname parent, pa.attname pcol
                from pg_constraint k join pg_class c on c.oid = k.conrelid join pg_class p on p.oid = k.confrelid
                join pg_attribute a on a.attrelid = c.oid and a.attnum = k.conkey[1]
                join pg_attribute pa on pa.attrelid = p.oid and pa.attnum = k.confkey[1]
               where k.contype = 'f' and cardinality(k.conkey) = 1 and c.relnamespace = 'public'::regnamespace and p.relnamespace = 'public'::regnamespace
                 and f ? p.relname and not f ? c.relname and c.relname <> all(skip)
               order by c.relname, k.conname loop
      f := f || jsonb_build_object(fk.child, format('%I in (select %I from public.%I where %s)', fk.col, fk.pcol, fk.parent, f->>fk.parent));
      added := true;
    end loop;
    exit when not added;
  end loop;
  for t in select key tbl, value #>> '{}' cond from jsonb_each(f) order by key loop
    strip := array(
      select a.attname::text from pg_attribute a where a.attrelid = ('public.' || quote_ident(t.tbl))::regclass and a.attnum > 0 and not a.attisdropped
         and (public.export_secret_col(t.tbl, a.attname)
              or (not p_files and ((a.attname = 'data' and a.atttypid = 'text'::regtype) or (t.tbl = 'companies' and a.attname = 'logo')))));
    -- an audit entry keeps a row of another table: its keys are judged by that table (an invitation's code)
    execute format('select coalesce(jsonb_agg(public.export_scrub(to_jsonb(x) - %L::text[]%s)), ''[]'') from public.%I x where %s', strip,
                   case when t.tbl = 'audit_log' then ' || jsonb_build_object(''data'', public.export_scrub(x.data, x.entity))' else '' end, t.tbl, t.cond) into rows;
    n := n + 1; tot := tot + jsonb_array_length(rows);
    res := res || jsonb_build_object(t.tbl, rows);
  end loop;
  return jsonb_build_object('company_id', p_company, 'exported_at', now(), 'with_files', p_files, 'tables', res, 'n_tables', n, 'n_rows', tot);
end $$;
revoke all on function public.company_export_data(uuid, boolean) from public, anon, authenticated;

-- the Waad team's export (0258) + a key for the company's stored files, for this export only (two hours, the same team member)
create or replace function public.platform_company_export(p_company uuid, p_reason text, p_files boolean default false) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare c public.companies; d jsonb; a public.export_requests; k text;
begin
  perform public.platform_need('export');
  perform public.platform_guard();
  select * into c from public.companies where id = p_company;
  if c.id is null then raise exception 'المنشأة غير موجودة'; end if;
  a := public.export_request_live(p_company);
  if a.id is null then raise exception 'لا توجد موافقة سارية من مالك المنشأة: اطلبها أولا، وتصلح لتصدير واحد خلال 48 ساعة'; end if;
  if (select count(*) from public.company_exports_log where by_user = auth.uid() and at > now() - interval '1 hour') >= 5 then
    raise exception 'حاولت التصدير كثيراً — انتظر ساعة ثم أعد المحاولة'; end if;
  update public.export_requests set status = 'used', used_at = now() where id = a.id and status = 'approved';
  if not found then raise exception 'استُخدمت موافقة المالك لتصدير آخر؛ اطلب موافقة جديدة'; end if;   -- one export per approval, even two at once
  insert into public.company_exports_log(company_ref, company_name, by_user, by_email, reason, with_files)
  values (c.id, c.name, auth.uid(), (select email from auth.users where id = auth.uid()),
          a.reason || ' · ' || coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'وافق المالك') || ' (' || coalesce(a.decided_name, '') || ')', coalesce(p_files, false));
  d := public.company_export_data(p_company, coalesce(p_files, false));
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data)
  values (p_company, auth.uid(), 'export', 'company', p_company::text, jsonb_build_object('files', p_files, 'by', 'waad', 'reason', a.reason, 'approval', a.id, 'tables', d->'n_tables', 'rows', d->'n_rows'));
  perform public.access_add(p_company, auth.uid(), 'فريق وعد', 'export', null, p_company::text, left(a.reason, 150));
  if coalesce(p_files, false) then
    delete from public.export_file_grants where expires_at < now();
    k := encode(gen_random_bytes(32), 'hex');
    insert into public.export_file_grants(token_hash, company_id, by_user, expires_at)
    values (encode(sha256(convert_to(k, 'UTF8')), 'hex'), p_company, auth.uid(), now() + interval '2 hours');
    d := d || jsonb_build_object('file_key', k);
  end if;
  return (d - 'n_tables' - 'n_rows') || jsonb_build_object('company_name', c.name, 'company_code', c.code);
end $$;
revoke all on function public.platform_company_export(uuid, text, boolean) from public, anon;
grant execute on function public.platform_company_export(uuid, text, boolean) to authenticated;

-- the files function asks this as the caller (their own login): the Storage places of up to 100 rows of the exported company
create or replace function public.platform_export_paths(p_key text, p_table text, p_ids uuid[]) returns table(id uuid, path text)
language plpgsql stable security definer set search_path = public as $$
declare g public.export_file_grants;
begin
  perform public.platform_need('export');
  perform public.platform_guard();
  if p_key is null or p_key !~ '^[0-9a-f]{64}$' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into g from public.export_file_grants x where x.token_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex') and x.by_user = auth.uid() and x.expires_at > now();
  if not found then raise exception 'انتهت مهلة تنزيل مرفقات هذا التصدير، اطلب موافقة جديدة من المالك' using errcode = '42501'; end if;
  if not p_table = any(public.file_tables()) then raise exception 'bad table'; end if;
  if coalesce(cardinality(p_ids), 0) > 100 then raise exception 'too many'; end if;
  return query execute format('select x.id, x.path from public.%I x where x.company_id = $1 and x.id = any($2) and x.path = x.company_id::text || ''/'' || %L || ''/'' || x.id::text',
                              p_table, p_table) using g.company_id, p_ids;
end $$;
revoke all on function public.platform_export_paths(text, text, uuid[]) from public, anon;
grant execute on function public.platform_export_paths(text, text, uuid[]) to authenticated;

/* ======================= 4. forecasts follow purchasing and branch limits ======================= */
-- the branch list of the caller; the scheduled run (pr_sys with no login) sees every branch, an alert asked by a member sees his
create or replace function public.pr_scope(p uuid) returns uuid[] language sql stable security definer set search_path = public as $$
  select case when public.pr_sys() and auth.uid() is null then null else public.branch_scope(p) end
$$;
revoke all on function public.pr_scope(uuid) from public, anon, authenticated;

-- purchase prices: the bills' prices are the purchasing department's (pb_read), and only bills of the caller's branches
create or replace function public.pr_prices(p_company uuid) returns table(item_id uuid, code text, name text, bills int, first_price numeric, last_price numeric, change_90 numeric, next_price numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare sc uuid[];
begin
  if not (public.premium_on(p_company) and (public.pr_sys() or coalesce(public.fin_can(p_company, 'purch'), false))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.pr_scope(p_company);
  return query
  with l as (select bl.item_id, b.date, bl.unit_price up from public.purchase_bill_lines bl join public.purchase_bills b on b.id = bl.bill_id
              where b.company_id = p_company and b.status = 'posted' and b.date > public.riyadh_today() - 730 and bl.unit_price > 0
                and (sc is null or coalesce(b.branch_id = any(sc), false))),
       f as (select item_id, count(*) n, regr_slope(up::float8, (extract(epoch from date::timestamp) / 86400)::float8)::numeric sl, avg(up) mu,
                    (array_agg(up order by date))[1] fp, (array_agg(up order by date desc))[1] lp from l group by item_id having count(*) >= 3)
  select i.id, i.code, i.name, f.n::int, round(f.fp, 2), round(f.lp, 2), round(100 * f.sl * 90 / nullif(f.mu, 0), 1), round(greatest(f.lp + f.sl * 90, 0), 2)
    from f join public.items i on i.id = f.item_id order by 7 desc nulls last;
end $$;

-- suppliers' delays: purchase orders of the caller's branches only
create or replace function public.pr_suppliers(p_company uuid) returns table(party_id uuid, name text, orders int, lead_days numeric, late_days numeric, late_pct numeric, open_orders jsonb)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare sc uuid[];
begin
  if not public.pr_g_stock(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.pr_scope(p_company);
  return query
  with r as (select o.party_id, o.id, o.date, o.expected_date, min(g.date) got from public.purchase_orders o join public.goods_receipts g on g.order_id = o.id and g.status = 'posted'
              where o.company_id = p_company and o.date > public.riyadh_today() - 730 and (sc is null or coalesce(o.branch_id = any(sc), false))
              group by o.party_id, o.id, o.date, o.expected_date),
       a as (select party_id, count(*) n, avg(got - date) lead, avg(greatest(got - expected_date, 0)) filter (where expected_date is not null) late,
                    100.0 * count(*) filter (where expected_date is not null and got > expected_date) / nullif(count(*) filter (where expected_date is not null), 0) lp from r group by party_id)
  select p.id, p.name, a.n::int, round(a.lead, 1), round(coalesce(a.late, 0), 1), round(coalesce(a.lp, 0), 1),
         coalesce((select jsonb_agg(jsonb_build_object('no', o.no, 'date', o.date, 'expected', o.expected_date, 'likely', coalesce(o.expected_date + round(coalesce(a.late, 0))::int, o.date + round(a.lead)::int)) order by o.date)
                     from public.purchase_orders o where o.party_id = p.id and o.status = 'open' and (sc is null or coalesce(o.branch_id = any(sc), false))
                      and not exists(select 1 from public.goods_receipts g where g.order_id = o.id and g.status = 'posted')), '[]')
    from a join public.parties p on p.id = a.party_id order by 6 desc, 2;
end $$;

-- stock run-out: quantities, value and sales pace of the caller's branches' warehouses only (the whole company for everyone else, as before)
create or replace function public.pr_stock(p_company uuid) returns table(item_id uuid, code text, name text, unit text, on_hand numeric, per_day numeric, runs_out date, days_left int, last_sale date, slow boolean, value numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today(); sc uuid[]; wh uuid[];
begin
  if not public.pr_g_stock(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.pr_scope(p_company);
  if sc is not null then wh := array(select w.id from public.warehouses w where w.company_id = p_company and coalesce(w.branch_id = any(sc), false)); end if;
  return query
  with s as (select i.id, i.code, i.name, i.unit,
                    coalesce((select sum(m.qty) from public.stock_moves m where m.item_id = i.id and (sc is null or coalesce(m.warehouse_id = any(wh), false))), 0) oh,
                    coalesce((select sum(m.value) from public.stock_moves m where m.item_id = i.id and (sc is null or coalesce(m.warehouse_id = any(wh), false))), 0) val,
                    coalesce((select -sum(m.qty) from public.stock_moves m where m.item_id = i.id and m.source in ('sale','return','production') and m.qty < 0 and m.date > d - 90
                                and (sc is null or coalesce(m.warehouse_id = any(wh), false))), 0) / 90.0 pd,
                    (select max(m.date) from public.stock_moves m where m.item_id = i.id and m.source = 'sale' and (sc is null or coalesce(m.warehouse_id = any(wh), false))) ls
               from public.items i where i.company_id = p_company and i.type = 'stock' and i.active)
  select s.id, s.code, s.name, s.unit, s.oh, round(s.pd, 3), case when s.pd > 0 and s.oh > 0 then d + floor(s.oh / s.pd)::int end, case when s.pd > 0 then floor(greatest(s.oh, 0) / s.pd)::int end,
         s.ls, s.oh > 0 and (s.ls is null or s.ls < d - 90 or (s.pd > 0 and s.oh / s.pd > 365)), round(coalesce(s.val, 0), 2)
    from s where s.oh > 0 or s.pd > 0 order by 8 nulls last, 2;
end $$;

-- batches that will not sell before expiry: batches and sales pace of the caller's branches' warehouses only. The batches are read
-- here (not through expiry_list, whose permission check refused the scheduled run, so the weekly alert never had them)
create or replace function public.pr_expiry(p_company uuid) returns table(item_id uuid, code text, name text, batch text, expiry date, qty numeric, per_day numeric, unsold numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today(); sc uuid[]; wh uuid[];
begin
  if not public.pr_g_stock(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.pr_scope(p_company);
  if sc is not null then wh := array(select w.id from public.warehouses w where w.company_id = p_company and coalesce(w.branch_id = any(sc), false)); end if;
  return query
  with x as (select b.item_id, b.batch, b.expiry, b.qty from public.stock_batches b
              where b.company_id = p_company and b.qty > 0.0005 and b.expiry is not null and b.expiry >= d and b.expiry <= d + 365
                and (sc is null or coalesce(b.warehouse_id = any(wh), false))),
       u as (select m.item_id, coalesce(-sum(m.qty), 0) / 90.0 pd from public.stock_moves m where m.company_id = p_company and m.source = 'sale' and m.date > d - 90
                and (sc is null or coalesce(m.warehouse_id = any(wh), false)) group by m.item_id)
  select i.id, i.code, i.name, x.batch, x.expiry, x.qty, round(coalesce(u.pd, 0), 3), round(greatest(x.qty - coalesce(u.pd, 0) * (x.expiry - d), 0), 2)
    from x join public.items i on i.id = x.item_id left join u on u.item_id = x.item_id
   where x.qty - coalesce(u.pd, 0) * (x.expiry - d) > 0 order by x.expiry;
end $$;

-- «customers who bought this also bought»: invoices of the caller's branches only
create or replace function public.pr_suggest(p_company uuid, p_party uuid) returns table(item_id uuid, code text, name text, buyers int)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare sc uuid[];
begin
  if not public.pr_g_sales(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.pr_scope(p_company);
  return query
  with b as (select distinct i.party_id, l.item_id from public.sales_invoices i join public.sales_invoice_lines l on l.invoice_id = i.id
              where i.company_id = p_company and i.status = 'posted' and i.date > public.riyadh_today() - 730 and (sc is null or coalesce(i.branch_id = any(sc), false))),
       mine as (select item_id from b where party_id = p_party),
       peers as (select b.party_id from b where b.item_id in (select item_id from mine) and b.party_id <> p_party group by b.party_id)
  select it.id, it.code, it.name, count(distinct b.party_id)::int from b join peers on peers.party_id = b.party_id join public.items it on it.id = b.item_id
   where b.item_id not in (select item_id from mine) and it.active group by it.id, it.code, it.name order by 4 desc, 3 limit 5;
end $$;

-- the till's busy hours (0265) and the reps (0264) with the same scope helper
create or replace function public.pr_pos_hours(p_company uuid) returns table(dow int, hour int, invoices int, sales numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare sc uuid[];
begin
  if not public.pr_g_sales(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.pr_scope(p_company);
  return query select extract(dow from s.created_at at time zone 'Asia/Riyadh')::int, extract(hour from s.created_at at time zone 'Asia/Riyadh')::int, count(*)::int, round(sum(s.total), 2)
    from public.sales_invoices s where s.company_id = p_company and s.pos_shift_id is not null and s.status = 'posted' and s.created_at > now() - interval '90 days'
     and (sc is null or coalesce(s.branch_id = any(sc), false))
   group by 1, 2 order by 1, 2;
end $$;

-- the cash forecast (0175) multiplied recurring invoices by 1.15 for every company: a company without a VAT number charges none
create or replace function public.pr_cashflow(p_company uuid, p_weeks int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today(); k int := least(greatest(coalesce(p_weeks, 13), 4), 26); exps jsonb; bal numeric; pay numeric; payday int; other numeric; w jsonb := '[]'; i int;
        ws date; we date; cin numeric; cout numeric; low int; vat_due numeric; ren jsonb;
        p_ar numeric; p_rec numeric; vf numeric; p_bills numeric; p_loans numeric; p_pay numeric; p_vat numeric; p_ren numeric; bills jsonb;
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- recurring invoices carry VAT only for a VAT-registered company (the same rule as the project claims, 0263)
  select case when nullif(btrim(coalesce(vat_no, '')), '') is null then 1 else 1.15 end into vf from public.companies where id = p_company;
  bal := coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                     where l.company_id = p_company and (a.code in ('1110','1120') or a.parent_code in ('1110','1120'))), 0);
  select coalesce(sum(pl.net), 0), coalesce(max(extract(day from r.pay_date))::int, 27) into pay, payday from public.payroll_lines pl join public.payroll_runs r on r.id = pl.run_id
   where r.company_id = p_company and r.id = (select id from public.payroll_runs where company_id = p_company and status in ('approved','paid') order by year desc, month desc limit 1);
  if pay = 0 then pay := coalesce((select sum(basic + housing + transport) from public.employees where company_id = p_company and (end_date is null or end_date >= d)), 0); end if;
  other := coalesce((select sum(amount) from public.payments where company_id = p_company and direction = 'out' and bill_id is null and date > d - 90), 0) / 13.0;
  vat_due := greatest(coalesce((select sum(credit - debit) from public.journal_lines where company_id = p_company and account_code = '2200'), 0)
                    - coalesce((select sum(debit - credit) from public.journal_lines where company_id = p_company and account_code = '1400'), 0), 0);
  ren := public.expat_renewals_raw(p_company)->'by_month';
  -- each expected collection keeps its customer (name, risk) so a recommendation can name who to call
  select coalesce(jsonb_agg(x || jsonb_build_object('name', c.name, 'risk', c.risk, 'late', c.avg_late)), '[]') into exps
    from public.pr_customers_pay(p_company) c, jsonb_array_elements(c.expected) x;
  for i in 0..k - 1 loop
    ws := d + i * 7; we := ws + 6;
    p_ar := coalesce((select sum((x->>'rem')::numeric) from jsonb_array_elements(exps) x where greatest((x->>'expected')::date, d) between ws and we), 0);
    p_rec := coalesce((select sum((select sum((l->>'qty')::numeric * (l->>'price')::numeric) from jsonb_array_elements(r.lines) l) * coalesce(vf, 1.15)) from public.recurring_invoices r
                      where r.company_id = p_company and r.active and r.next_date between ws and we), 0);
    p_bills := coalesce((select sum(b.total - public.paid_on(b.id)) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.total - public.paid_on(b.id) > 0.009
                       and greatest(b.due_date, d) between ws and we), 0);
    p_loans := coalesce((select sum(principal + profit) from public.facility_instalments where company_id = p_company and paid_on is null and greatest(due, d) between ws and we), 0);
    p_pay := case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g)::int = least(payday, extract(day from (date_trunc('month', g) + interval '1 month - 1 day'))::int)) then pay else 0 end;
    p_vat := case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g) = 28 and extract(month from g)::int % 3 = 1) then vat_due else 0 end;
    p_ren := coalesce((select sum((x->>'amount')::numeric) from jsonb_array_elements(ren) x where (x->>'month')::date between ws and we
                       or ((x->>'month')::date < d and i = 0)), 0);
    cin := p_ar + p_rec;
    cout := p_bills + p_loans + p_pay + p_vat + p_ren + other;
    bal := bal + cin - cout;
    w := w || jsonb_build_object('week', ws, 'in', round(cin, 2), 'out', round(cout, 2), 'balance', round(bal, 2), 'low', bal < pay,
      'parts', jsonb_build_object('ar', round(p_ar, 2), 'rec', round(p_rec, 2), 'bills', round(p_bills, 2), 'loans', round(p_loans, 2), 'pay', round(p_pay, 2),
                                  'vat', round(p_vat, 2), 'ren', round(p_ren, 2), 'other', round(other, 2)));
  end loop;
  select min((x->>'i')::int) into low from (select jsonb_build_object('i', n, 'b', e) x from jsonb_array_elements(w) with ordinality t(e, n) where (e->>'low')::boolean) q;
  -- the supplier bills that fall in the period (for «ask to defer» recommendations and the «delay payments» scenario)
  select coalesce(jsonb_agg(jsonb_build_object('no', b.no, 'name', p.name, 'due', greatest(b.due_date, d), 'rem', round(b.total - public.paid_on(b.id), 2)) order by greatest(b.due_date, d)), '[]') into bills
    from public.purchase_bills b join public.parties p on p.id = b.party_id
   where b.company_id = p_company and b.status = 'posted' and b.total - public.paid_on(b.id) > 0.009 and greatest(b.due_date, d) <= d + k * 7 - 1;
  return jsonb_build_object('weeks', w, 'payroll', round(pay, 2), 'other_weekly', round(other, 2), 'vat_due', round(vat_due, 2), 'first_low_week', low,
    'opening', round(coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                     where l.company_id = p_company and (a.code in ('1110','1120') or a.parent_code in ('1110','1120'))), 0), 2),
    'collections', (select coalesce(jsonb_agg(jsonb_build_object('no', x->>'no', 'name', x->>'name', 'risk', (x->>'risk')::int, 'rem', (x->>'rem')::numeric,
                       'expected', greatest((x->>'expected')::date, d), 'due', (x->>'due')::date) order by greatest((x->>'expected')::date, d)), '[]')
                      from jsonb_array_elements(exps) x where greatest((x->>'expected')::date, d) <= d + k * 7 - 1),
    'bills', bills);
end $$;

do $g$ declare f text; begin
  foreach f in array array['pr_cashflow(uuid, int)','pr_prices(uuid)','pr_suppliers(uuid)','pr_stock(uuid)','pr_expiry(uuid)','pr_suggest(uuid, uuid)','pr_pos_hours(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $g$;

/* ======================= 5. Rasheed's unanswered questions: 90 days, by the scheduled job ======================= */
create or replace function public.assistant_miss_add(p_company uuid, p_q text) returns void
language plpgsql security definer set search_path = public as $$
declare v_h text;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.assistant_misses where company_id = p_company and at < now() - interval '90 days';   -- before any early return
  if length(trim(coalesce(p_q, ''))) < 2 then return; end if;
  v_h := md5('assistant_miss:' || coalesce((select auth.uid())::text, ''));
  perform pg_advisory_xact_lock(hashtext(v_h));
  delete from public.assistant_miss_hits where at < now() - interval '1 day';
  if (select count(*) from public.assistant_miss_hits where assistant_miss_hits.h = v_h and at > now() - interval '1 day') >= 50 then return; end if;
  if (select count(*) from public.assistant_misses where company_id = p_company and at > now() - interval '90 days') >= 3000 then return; end if;
  insert into public.assistant_miss_hits(h) values (v_h);
  insert into public.assistant_misses(company_id, q) values (p_company, left(public.assistant_mask(regexp_replace(trim(p_q), '\s+', ' ', 'g')), 300));
end $$;
revoke all on function public.assistant_miss_add(uuid, text) from public, anon;
grant execute on function public.assistant_miss_add(uuid, text) to authenticated;

-- the notify job (every 10 minutes) calls this: every company's questions past 90 days, and the per-person counters past a day
create or replace function public.assistant_misses_purge() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  delete from public.assistant_misses where at < now() - interval '90 days';
  get diagnostics n = row_count;
  delete from public.assistant_miss_hits where at < now() - interval '1 day';
  return n;
end $$;
revoke all on function public.assistant_misses_purge() from public, anon, authenticated;
grant execute on function public.assistant_misses_purge() to service_role;

/* ======================= 6. law firm applications confirmed by e-mail (WAD-87) ======================= */
alter table public.law_firm_applications drop constraint if exists law_firm_applications_status_check;
alter table public.law_firm_applications add constraint law_firm_applications_status_check check (status in ('unconfirmed','new','approved','rejected','spam'));
alter table public.law_firm_applications add column if not exists confirm_hash text;
alter table public.law_firm_applications add column if not exists confirm_until timestamptz;
alter table public.law_firm_applications add column if not exists confirmed_at timestamptz;
alter table public.law_firm_applications add column if not exists dups text[] not null default '{}';   -- the same licence / mobile / registration as another open application
create unique index if not exists law_firm_applications_confirm on public.law_firm_applications(confirm_hash) where confirm_hash is not null;
create index if not exists law_firm_applications_status on public.law_firm_applications(status, confirm_until);

-- how many applications a device and an e-mail address sent (hashes only, cleared after a day)
create table if not exists public.law_firm_apply_hits (k text not null, at timestamptz not null default now());
create index if not exists law_firm_apply_hits_k on public.law_firm_apply_hits(k, at);
alter table public.law_firm_apply_hits enable row level security;
revoke all on public.law_firm_apply_hits from public, anon, authenticated;

alter table public.mail_outbox drop constraint if exists mail_outbox_kind_check;
alter table public.mail_outbox add constraint mail_outbox_kind_check check (kind in ('csign','board','lawfirm','lawco','lawinvite','lawapply'));

create or replace function public.law_firm_apply(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare t text := btrim(coalesce(p->>'firm_type', '')); arr text[]; langs text[]; ph text := regexp_replace(coalesce(p->>'phone', ''), '[\s-]', '', 'g');
        sa text := upper(replace(btrim(coalesce(p->>'short_address', '')), ' ', '')); mu text := nullif(btrim(coalesce(p->>'map_url', '')), ''); wb text := nullif(btrim(coalesce(p->>'website', '')), '');
        em text := lower(btrim(coalesce(p->>'email', ''))); hdr text := nullif(current_setting('request.headers', true), ''); v_ip text; k_ip text; k_em text; tok text; aid uuid;
begin
  if coalesce((p->'consents'->>'licence')::boolean, false) is not true or coalesce((p->'consents'->>'confidential')::boolean, false) is not true
     or coalesce((p->'consents'->>'accurate')::boolean, false) is not true or coalesce((p->'consents'->>'verify')::boolean, false) is not true then
    raise exception 'وافق على الإقرارات الأربعة لإرسال الطلب'; end if;
  if t not in ('individual','professional_company','foreign') then raise exception 'اختر نوع المكتب'; end if;
  if t = 'professional_company' and length(btrim(coalesce(p->>'cr_no', ''))) < 5 then raise exception 'اكتب رقم سجل الشركة المهنية'; end if;
  if length(btrim(coalesce(p->>'name', ''))) < 3 then raise exception 'اكتب اسم المكتب'; end if;
  if btrim(coalesce(p->>'license_no', '')) !~ '^[0-9A-Za-z/ -]{3,40}$' then raise exception 'رقم ترخيص المكتب غير صحيح'; end if;
  if btrim(coalesce(p->>'applicant_license', '')) !~ '^[0-9A-Za-z/ -]{3,40}$' then raise exception 'رقم رخصة المحاماة غير صحيح'; end if;
  if coalesce(p->>'applicant_role', '') not in ('owner','partner','manager','lawyer') then raise exception 'اختر صفتك في المكتب'; end if;
  if length(btrim(coalesce(p->>'contact', ''))) < 5 then raise exception 'اكتب اسمك الكامل'; end if;
  if em !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(em) > 200 then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if ph !~ '^(05[0-9]{8}|\+?9665[0-9]{8})$' then raise exception 'رقم الجوال بصيغة 05XXXXXXXX'; end if;
  if length(btrim(coalesce(p->>'city', ''))) < 2 then raise exception 'اختر المدينة'; end if;
  if length(btrim(coalesce(p->>'address', ''))) < 5 then raise exception 'اكتب عنوان المكتب (الحي والشارع)'; end if;
  if sa <> '' and sa !~ '^[A-Z]{4}[0-9]{4}$' then raise exception 'العنوان الوطني المختصر 4 حروف ثم 4 أرقام، مثل RRRD2929'; end if;
  if mu is not null and mu !~* '^https://[^\s]{6,290}$' then raise exception 'رابط الخرائط يبدأ بـ https://'; end if;
  if wb is not null and wb !~* '^(https?://)?[a-z0-9-]+(\.[a-z0-9-]+)+(/[^\s]*)?$' then raise exception 'الموقع الإلكتروني غير صحيح'; end if;
  if coalesce((p->>'lawyers_count')::int, 0) < 1 then raise exception 'اكتب عدد المحامين المرخصين في المكتب'; end if;
  arr := array(select left(btrim(x), 60) from jsonb_array_elements_text(coalesce(p->'specialties', '[]')) x where btrim(x) <> '' limit 15);
  if coalesce(array_length(arr, 1), 0) = 0 then raise exception 'اختر تخصصا واحدا على الأقل'; end if;
  langs := array(select left(btrim(x), 30) from jsonb_array_elements_text(coalesce(p->'languages', '[]')) x where btrim(x) <> '' limit 8);
  begin v_ip := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v_ip := null; end;
  k_ip := 'ip:' || md5('law_firm_apply:' || coalesce(v_ip, 'unknown')); k_em := 'em:' || md5('law_firm_apply:' || em);
  perform pg_advisory_xact_lock(hashtext('law_firm_apply'));
  -- unconfirmed applications past their day are gone (with their unsent e-mail): they count toward nothing
  delete from public.mail_outbox o where o.kind = 'lawapply' and o.status = 'queued'
     and o.ref_id in (select a.id from public.law_firm_applications a where a.status = 'unconfirmed' and a.confirm_until < now());
  delete from public.law_firm_applications where status = 'unconfirmed' and confirm_until < now();
  delete from public.law_firm_apply_hits where at < now() - interval '1 day';
  -- one device: 5 a day; one address: 3 confirmation e-mails a day (nobody's inbox is flooded through Waad)
  if (select count(*) from public.law_firm_apply_hits where k = k_ip) >= 5 then raise exception 'طلبات كثيرة من هذا الجهاز اليوم، حاول غدا أو تواصل معنا'; end if;
  if (select count(*) from public.law_firm_apply_hits where k = k_em) >= 3 then raise exception 'أرسلنا رسائل تأكيد كثيرة لهذا البريد اليوم، افتح أحدثها أو حاول غدا'; end if;
  -- a storage ceiling on waiting confirmations only (each lasts a day); confirmed applications are never limited by them
  if (select count(*) from public.law_firm_applications where status = 'unconfirmed') >= 3000 then raise exception 'استقبال الطلبات متوقف مؤقتا، حاول بعد ساعات أو تواصل معنا'; end if;
  -- a confirmed application from this same address is already with the team (the address was proven by its owner)
  if exists(select 1 from public.law_firm_applications where status = 'new' and lower(email) = em) then raise exception 'وصلنا طلب مؤكد بهذا البريد، سنتواصل معكم'; end if;
  insert into public.law_firm_apply_hits(k) values (k_ip), (k_em);
  tok := encode(gen_random_bytes(32), 'hex');
  insert into public.law_firm_applications(name, license_no, city, specialties, contact_name, email, phone, note, firm_type, cr_no, address, founded_year, lawyers_count,
    languages, website, applicant_role, applicant_license, consents, short_address, map_url, status, confirm_hash, confirm_until)
  values (btrim(p->>'name'), btrim(p->>'license_no'), btrim(p->>'city'), arr, btrim(p->>'contact'), em, ph, nullif(btrim(coalesce(p->>'note', '')), ''),
    t, nullif(btrim(coalesce(p->>'cr_no', '')), ''), btrim(p->>'address'), nullif(p->>'founded_year', '')::int, (p->>'lawyers_count')::int,
    langs, wb, p->>'applicant_role', btrim(p->>'applicant_license'),
    jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true, 'at', now()), nullif(sa, ''), mu,
    'unconfirmed', encode(sha256(convert_to(tok, 'UTF8')), 'hex'), now() + interval '24 hours')
  returning id into aid;
  insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
  values (null, 'lawapply', em, aid, jsonb_build_object('token', tok, 'firm', btrim(p->>'name'), 'name', btrim(p->>'contact')));
end $$;
revoke all on function public.law_firm_apply(jsonb) from public;
grant execute on function public.law_firm_apply(jsonb) to anon, authenticated;

-- the link in the e-mail: the application reaches the team. The same licence, mobile or registration as another open application
-- is not refused (anyone can type them): the team sees it marked and checks the licence as always.
create or replace function public.law_firm_apply_confirm(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.law_firm_applications; d text[];
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'رابط التأكيد غير صالح'; end if;
  perform pg_advisory_xact_lock(hashtext('law_firm_apply'));
  select * into a from public.law_firm_applications where confirm_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  if not found or (a.status = 'unconfirmed' and a.confirm_until < now()) then raise exception 'انتهت صلاحية رابط التأكيد، أرسل الطلب مرة أخرى'; end if;
  if a.status <> 'unconfirmed' then return jsonb_build_object('ok', true, 'already', true, 'name', a.name); end if;
  if exists(select 1 from public.law_firm_applications where status = 'new' and lower(email) = lower(a.email)) then
    delete from public.law_firm_applications where id = a.id;
    return jsonb_build_object('ok', true, 'already', true, 'name', a.name); end if;
  if (select count(*) from public.law_firm_applications where status = 'new') >= 1000 then raise exception 'استقبال الطلبات متوقف مؤقتا، تواصل معنا'; end if;
  d := array_remove(array[
    case when exists(select 1 from public.law_firm_applications x where x.status in ('new','approved') and x.id <> a.id and lower(btrim(x.license_no)) = lower(btrim(a.license_no))) then 'license' end,
    case when exists(select 1 from public.law_firm_applications x where x.status in ('new','approved') and x.id <> a.id
                       and right(regexp_replace(x.phone, '[^0-9]', '', 'g'), 9) = right(regexp_replace(a.phone, '[^0-9]', '', 'g'), 9)) then 'phone' end,
    case when a.cr_no is not null and exists(select 1 from public.law_firm_applications x where x.status in ('new','approved') and x.id <> a.id and lower(btrim(x.cr_no)) = lower(btrim(a.cr_no))) then 'cr' end], null);
  update public.law_firm_applications set status = 'new', confirmed_at = now(), created_at = now(), dups = d where id = a.id;
  -- other unconfirmed copies sent from the same address are no longer needed
  delete from public.mail_outbox o where o.kind = 'lawapply' and o.status = 'queued'
     and o.ref_id in (select x.id from public.law_firm_applications x where x.status = 'unconfirmed' and lower(x.email) = lower(a.email));
  delete from public.law_firm_applications where status = 'unconfirmed' and lower(email) = lower(a.email);
  return jsonb_build_object('ok', true, 'name', a.name);
end $$;
revoke all on function public.law_firm_apply_confirm(text) from public;
grant execute on function public.law_firm_apply_confirm(text) to anon, authenticated;

-- the notify job: expired confirmations and old counters (counts only)
create or replace function public.law_firm_apply_expire() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform pg_advisory_xact_lock(hashtext('law_firm_apply'));
  delete from public.mail_outbox o where o.kind = 'lawapply' and o.status = 'queued'
     and not exists(select 1 from public.law_firm_applications a where a.id = o.ref_id and a.status = 'unconfirmed' and a.confirm_until > now());
  delete from public.law_firm_applications where status = 'unconfirmed' and confirm_until < now();
  get diagnostics n = row_count;
  delete from public.law_firm_apply_hits where at < now() - interval '1 day';
  return n;
end $$;
revoke all on function public.law_firm_apply_expire() from public, anon, authenticated;
grant execute on function public.law_firm_apply_expire() to service_role;

-- the e-mails due: confirmation e-mails only while their application waits, and at most 150 a day (the mail account's daily
-- allowance stays for contracts, portals and reports even under a flood)
create or replace function public.mail_outbox_due() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'to', to_email, 'payload', payload) order by created_at), '[]')
    from (select o.* from public.mail_outbox o where o.status = 'queued'
             and (o.kind <> 'lawapply' or (exists(select 1 from public.law_firm_applications a where a.id = o.ref_id and a.status = 'unconfirmed' and a.confirm_until > now())
                                           and (select count(*) from public.mail_outbox s where s.kind = 'lawapply' and s.status = 'sent' and s.sent_at > now() - interval '1 day') < 150))
           order by o.created_at limit 100) x
$$;
revoke all on function public.mail_outbox_due() from public, anon, authenticated;
grant execute on function public.mail_outbox_due() to service_role;

-- the team sees confirmed applications only
create or replace function public.platform_law_firms() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'firms', coalesce((select jsonb_agg(to_jsonb(f) || jsonb_build_object(
        'requests', (select count(*) from public.law_firm_requests r where r.firm_id = f.id),
        'accepted', (select count(*) from public.law_firm_requests r where r.firm_id = f.id and (r.status = 'accepted' or (r.status = 'closed' and r.answered_at is not null))),
        'month', (select count(*) from public.law_firm_requests r where r.firm_id = f.id and r.created_at >= date_trunc('month', now())),
        'rating', (select round(avg(r.rating)::numeric, 1) from public.law_firm_requests r where r.firm_id = f.id and r.rating is not null),
        'users', (select count(*) from public.law_firm_users u where u.firm_id = f.id and u.active),
        'invited', (select max(i.expires_at) - interval '14 days' from public.law_firm_invites i where i.firm_id = f.id)) order by f.name) from public.law_firms f), '[]'),
    'applications', coalesce((select jsonb_agg(to_jsonb(a) - 'confirm_hash' order by a.created_at desc) from public.law_firm_applications a where a.status <> 'unconfirmed'), '[]'));
end $$;
revoke all on function public.platform_law_firms() from public, anon;
grant execute on function public.platform_law_firms() to authenticated;

-- «رفض المحدد كمزعج»: confirmed applications the team judges fake, in one step (they no longer block anything)
create or replace function public.platform_law_apps_spam(p_ids uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.platform_need('subs');
  if coalesce(cardinality(p_ids), 0) > 500 then raise exception 'too many'; end if;
  update public.law_firm_applications set status = 'spam', decided_at = now() where id = any(p_ids) and status = 'new' and verified_at is null;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.platform_law_apps_spam(uuid[]) from public, anon;
grant execute on function public.platform_law_apps_spam(uuid[]) to authenticated;

notify pgrst, 'reload schema';
