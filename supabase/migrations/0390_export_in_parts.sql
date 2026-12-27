-- 0390: the full copy of a company's data in parts, and the one-call copy without the waste (the ten-company trial, 27 December 2026: 12 s for a company
-- of 8 people, 90 s for one of 60; a signed-in call on the live service is stopped at 8 s).
-- What was slow: the answer was copied whole once for each of about 1,000 tables, every row was searched for secret words even where the table has no
-- place for them, and removed columns (attachments) were read before being removed.
-- Now: export_plan (which tables, and which rows of each) and export_row_sql (how a row is written) hold the rules of 0055, 0270, 0307, 0358, 0362 once;
-- company_export_data uses them in one call, and company_export_start / platform_export_start + company_export_part in many short ones:
--   * the start asks for the right, counts towards five an hour, uses the owner's approval (the platform's copy), writes the change log, the
--     access log and the exports log, once, and keeps the plan on the server;
--   * a part continues from a place (table, last key) for about a second, and says where the next begins. It asks again, every time, that the same person
--     started it, that the start has not expired and that the right still holds; the walls are those of the moment and of that person;
--   * asking for the same part again is harmless, so one that failed is asked again and the copy goes on.

create or replace function public.zz_p390(p_fn text, p_old text, p_new text, p_n int default 1) returns void language plpgsql set search_path = public as $$
declare o oid; d text; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_old, ''))) / length(p_old);
  if n <> p_n then raise exception '0390: % found % times (expected %)', p_fn, n, p_n; end if;
  execute replace(d, p_old, p_new);
end $$;
revoke all on function public.zz_p390(text, text, text, int) from public, anon, authenticated;

/* ================= three older holes, closed with it (review of 27 December 2026) ================= */
-- 1. secrets whose column has another name than the usual: the refresh token of the recruitment mailbox, the password of an outsider's report, the key of
--    an unsubscribe link; and hashes short secrets can be guessed from, sessions, and the marks behind an anonymous suggestion. A database test reads
--    every exported column's name and stops at a new one that looks like a secret and has no reason written beside it.
create or replace function public.export_secret_col(p_table text, p_col text) returns boolean language sql immutable set search_path = public as $$
  select p_col ~ '^(secret|token|key_hash|private_pem|private_key|nonce|chat_key|shop_key|att_device_hash|refresh|pin_hash|code_hash|sess_hash|token_hash|author_key|voter_key)$' or p_col ~ '_token$' or p_col ~ '^csid_'
      or (p_table = 'kiosk_pins' and p_col = 'hash') or (p_table = 'invites' and p_col = 'code') or (p_table in ('mkt_unsub_keys', 'kiosk_punch_keys') and p_col = 'key') or (p_table = 'report_outsider_keys' and p_col = 'pw') $$;
select public.zz_p390('export_scrub', '|att_device_hash|csid_', '|att_device_hash|refresh|pin_hash|code_hash|sess_hash|token_hash|author_key|voter_key|csid_');

-- 2. the change log of a confidential record: a system admin who may not open a confidential letter, or an owner a confidential directive he is no party
--    to, read its words in «سجل التغييرات» (#/changes: field_changes, field_changes_page), in the recycle bin's titles and in the table itself.
--    audit_open = may the caller open this record; audit_fact = who, when and which record, without its words.
create or replace function public.audit_conf(p_entity text, p_id text, d jsonb) returns boolean language sql stable security definer set search_path = public as $$
  select case p_entity
    when 'corr_items' then coalesce((select c.conf from public.corr_items c where c.id::text = p_id), d->'new'->>'conf', d->>'conf', 'confidential') <> 'normal'
    when 'corr_refs' then coalesce((select c.conf from public.corr_items c where c.id::text = coalesce(d->'new'->>'item_id', d->>'item_id')), 'confidential') <> 'normal'
    when 'exec_directives' then coalesce((select x.conf from public.exec_directives x where x.id::text = p_id), d->'new'->>'conf', d->>'conf', 'confidential') <> 'normal'
    else false end $$;
create or replace function public.audit_open(p_entity text, p_id text, d jsonb) returns boolean language sql stable security definer set search_path = public as $$
  select case p_entity
    when 'corr_items' then not public.audit_conf(p_entity, p_id, d) or p_id in (select x::text from public.my_corr_ids() x)
    when 'corr_refs' then not public.audit_conf(p_entity, p_id, d) or coalesce(d->'new'->>'item_id', d->>'item_id') in (select x::text from public.my_corr_ids() x)
    when 'exec_directives' then not public.audit_conf(p_entity, p_id, d) or p_id in (select x::text from public.my_dir_ids() x)
    when 'legal_invoice_lines' then not exists(select 1 from public.legal_invoices i where i.id::text = coalesce(d->'new'->>'invoice_id', d->>'invoice_id')
           and (i.case_id in (select h from public.legal_hidden_ids() h) or i.matter_id in (select h from public.legal_hidden_ids() h)))
    else true end $$;
create or replace function public.audit_fact(p_entity text, p_id text, d jsonb) returns jsonb language sql immutable set search_path = public as $$
  select case when d ? 'new' and d ? 'old' then jsonb_build_object('old', f - 'body', 'new', f) else f end
    from (select jsonb_strip_nulls(jsonb_build_object('id', p_id, 'no', coalesce(d->'new'->>'no', d->>'no'), 'item_id', coalesce(d->'new'->>'item_id', d->>'item_id'), 'body', 'سري: لا يُعرض هنا')) f) z $$;
-- what a screen shows of one row of the log
create or replace function public.audit_seen(p_entity text, p_id text, d jsonb) returns jsonb language sql stable security definer set search_path = public as $$
  select case when public.audit_open(p_entity, p_id, d) then d else public.audit_fact(p_entity, p_id, d) end $$;
-- a line of an invoice of a hidden case follows its invoice, as in the invoice's own rule
select public.zz_p390('audit_row_ok', 'and public.audit_ref(p_entity, p_id, p_data) not in', 'and (p_entity <> ''legal_invoice_lines'' or public.audit_open(p_entity, p_id, p_data)) and public.audit_ref(p_entity, p_id, p_data) not in');
select public.zz_p390('field_changes_page', 'select a.* from public.audit_log a
', 'select a.id, a.at, a.actor, a.action, a.entity, a.entity_id, a.ip, a.via, case when a.entity in (''corr_items'',''corr_refs'',''exec_directives'') then public.audit_seen(a.entity, a.entity_id, a.data) else a.data end as data from public.audit_log a
');
select public.zz_p390('field_changes', 'jsonb_each(coalesce(a.data->''new'', ''{}''::jsonb)) n left join jsonb_each(coalesce(a.data->''old'', ''{}''::jsonb)) o', 'jsonb_each(coalesce(case when a.entity in (''corr_items'',''corr_refs'',''exec_directives'') then public.audit_seen(a.entity, a.entity_id, a.data) else a.data end->''new'', ''{}''::jsonb)) n left join jsonb_each(coalesce(case when a.entity in (''corr_items'',''corr_refs'',''exec_directives'') then public.audit_seen(a.entity, a.entity_id, a.data) else a.data end->''old'', ''{}''::jsonb)) o');
select public.zz_p390('trash_list', '''label'', left(coalesce(', '''label'', left(coalesce(case when not public.audit_open(a.entity, a.entity_id, a.data) then coalesce(a.data->>''no'', ''—'') end, ');
drop policy if exists audit_private on public.audit_log;
create policy audit_private on public.audit_log as restrictive for select to authenticated using (case when entity in ('corr_items', 'corr_refs', 'exec_directives', 'legal_invoice_lines') then public.audit_open(entity, entity_id, data) else true end);

-- 3. a request for one person's data (dsr_export, asked for by HR) listed his complaints, those without a name and those to the owner included, and
--    whatever else a wall keeps. The walls hold there too; the sentence is always written, so it tells nothing about him.
select public.zz_p390('dsr_export', 'where company_id = $1 and employee_id = $2 limit 5000) x'', t)', 'x where company_id = $1 and employee_id = $2 and (%s) limit 5000) x'', t, case when t = ''grievances'' then ''not x.anonymous and public.grievance_handler(x.company_id, x.to_whom)'' else coalesce(public.export_wall(t, p_company), ''true'') end)');
select public.zz_p390('dsr_export', 'jsonb_agg(to_jsonb(x) - ''''data'''' - ''''path'''' - ''''photo'''' - ''''in_photo'''' - ''''out_photo'''')', 'jsonb_agg(public.export_scrub(to_jsonb(x) - ''''data'''' - ''''path'''' - ''''photo'''' - ''''in_photo'''' - ''''out_photo'''', %L))');
select public.zz_p390('dsr_export', 'x'', t, case', 'x'', t, t, case');
select public.zz_p390('dsr_export', '''tables'', out)', '''tables'', out, ''note'', ''لا يتضمن الملف البلاغات المقدمة دون اسم ولا السجلات السرية. يطّلع صاحب البلاغ على بلاغه من صفحته في النظام.'')');

/* ================= the rules, once ================= */
-- which tables and which of their rows: those with a company_id; then, up to four steps, those that hang on them by a foreign key
create or replace function public.export_plan(p_company uuid) returns table(n int, tbl text, cond text) language plpgsql stable security definer set search_path = public as $$
declare f jsonb := jsonb_build_object('companies', format('id = %L', p_company)); g jsonb; fks jsonb; r record; pass int;
  skip text[] := array['client_errors', 'doc_sequences', 'platform_admins', 'platform_settings', 'zatca_secrets', 'zatca_unit_secrets', 'portal_links', 'company_exports_log', 'company_deletions',
                       'recruit_mailbox_secrets', 'support_mailbox_secrets', 'store_link_secrets', 'store_link_starts', 'export_file_grants', 'mail_outbox', 'file_trash', 'file_sweep_key', 'face_templates', 'face_consents', 'att_photo_free',
                       'export_starts'];
begin
  select f || coalesce(jsonb_object_agg(c.relname, format('company_id = %L', p_company)), '{}') into f from pg_class c join pg_attribute a on a.attrelid = c.oid
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attname = 'company_id' and not a.attisdropped and c.relname <> all(skip);
  -- the foreign keys of the tables left, read once
  select coalesce(jsonb_agg(jsonb_build_array(c.relname, a.attname, p.relname, pa.attname) order by c.relname, k.conname), '[]') into fks
    from pg_constraint k join pg_class c on c.oid = k.conrelid join pg_class p on p.oid = k.confrelid
    join pg_attribute a on a.attrelid = c.oid and a.attnum = k.conkey[1] join pg_attribute pa on pa.attrelid = p.oid and pa.attnum = k.confkey[1]
   where k.contype = 'f' and cardinality(k.conkey) = 1 and c.relnamespace = 'public'::regnamespace and p.relnamespace = 'public'::regnamespace and not f ? c.relname and c.relname <> all(skip);
  for pass in 1..4 loop
    g := '{}';
    for r in select distinct on (x.child) x.child, x.v from (select e.v->>0 child, e.v, e.o from jsonb_array_elements(fks) with ordinality e(v, o)) x where f ? (x.v->>2) and not f ? x.child order by x.child, x.o loop
      g := g || jsonb_build_object(r.child, format('%I in (select %I from public.%I where %s)', r.v->>1, r.v->>3, r.v->>2, f->>(r.v->>2)));
    end loop;
    exit when g = '{}'::jsonb;
    f := f || g;
  end loop;
  return query select (row_number() over (order by e.key))::int, e.key, e.value #>> '{}' from jsonb_each(f) e;
end $$;

-- how a row of a table is written: «cols» its columns without the secret ones (and the attachments unless asked for), with what is secret taken out of
-- its json; «heavy» about how much it weighs: what it carries, read without opening it, and its columns; «pk» the key a long table is read by: after its company, the next column of an
-- index that begins with the company, then its own key. By its own key alone the server would walk past the rows of all other companies (a change log of
-- millions). «fast» = such an index was found
create or replace function public.export_row_sql(p_tbl text, p_company uuid, p_files boolean) returns table(cols text, heavy text, pk text, keys text, types text[], fast boolean) language sql stable security definer set search_path = public as $$
  with a as (select t.attname::text nm, t.attnum, t.atttypid, t.attlen, format_type(t.atttypid, null) ty from pg_attribute t where t.attrelid = ('public.' || quote_ident(p_tbl))::regclass and t.attnum > 0 and not t.attisdropped
      and not (public.export_secret_col(p_tbl, t.attname)
        or (p_tbl in ('attendance', 'att_face_refs') and t.attname in ('in_photo', 'out_photo', 'photo') and exists(select 1 from public.face_reviewers fr where fr.company_id = p_company))
        or (not p_files and ((t.attname = 'data' and t.atttypid = 'text'::regtype) or (p_tbl = 'companies' and t.attname = 'logo'))))),
   p as (select t.attname::text nm, format_type(t.atttypid, null) ty, o.n from pg_index i cross join lateral unnest(i.indkey::int2[]) with ordinality o(num, n) join pg_attribute t on t.attrelid = i.indrelid and t.attnum = o.num
      where i.indrelid = ('public.' || quote_ident(p_tbl))::regclass and i.indisprimary),
   v as (select t.attname::text nm, format_type(t.atttypid, null) ty from pg_index i join pg_class ic on ic.oid = i.indexrelid join pg_am am on am.oid = ic.relam and am.amname = 'btree' join pg_attribute co on co.attrelid = i.indrelid and co.attname = 'company_id'
        join pg_attribute t on t.attrelid = i.indrelid and t.attnum = i.indkey[1] and t.attnotnull
      where i.indrelid = ('public.' || quote_ident(p_tbl))::regclass and i.indisvalid and i.indpred is null and i.indkey[0] = co.attnum
      order by t.attname in (select p.nm from p) desc, t.atttypid in ('date'::regtype, 'timestamptz'::regtype) desc, t.attname limit 1),
   k as (select v.nm, v.ty, 0::bigint n from v where not exists(select 1 from p where p.nm = v.nm) and exists(select 1 from p) union all
         select p.nm, p.ty, case when exists(select 1 from v where v.nm = p.nm) then 1 else 2 end * 100 + p.n from p)
  select (select string_agg(case
             -- an audit entry keeps a row of another table: its keys are judged by that table (an invitation's code)
             -- of a confidential letter, its referral or a directive: the fact without the words, as the record itself stays out of the file
             when p_tbl = 'audit_log' and a.nm = 'data' then 'case when x.entity in (''corr_items'', ''corr_refs'', ''exec_directives'') and public.audit_conf(x.entity, x.entity_id, x.data) then public.audit_fact(x.entity, x.entity_id, x.data) else public.audit_shown(x.entity, public.export_scrub(x.data, x.entity)) end as data'
             -- who complained without a name is told to nobody: not in the complaint, not in his own messages, not as the one a fault met on the way
             when p_tbl = 'grievances' and a.nm = 'employee_id' then 'case when x.anonymous then null else x.employee_id end as employee_id'
             when p_tbl = 'grievance_messages' and a.nm = 'by_user' then 'case when x.side = ''reporter'' and exists(select 1 from public.grievances g where g.id = x.grievance_id and g.anonymous) then null else x.by_user end as by_user'
             when p_tbl in ('server_errors', 'client_errors') and a.nm = 'user_id' then 'case when concat_ws('' '', x.src, x.fn) ~* ''(grievance|sugg|survey|wb_)'' then null else x.user_id end as user_id'
             when a.atttypid in ('jsonb'::regtype, 'json'::regtype) or a.ty in ('jsonb[]', 'json[]') then format('public.export_scrub(to_jsonb(x.%1$I)) as %1$I', a.nm)
             else format('x.%I', a.nm) end, ', ' order by a.attnum) from a),
         coalesce((select string_agg(format('coalesce(pg_column_size(x.%I), 0)', a.nm), ' + ') from a where a.attlen = -1 and a.atttypid in ('text'::regtype, 'jsonb'::regtype, 'json'::regtype, 'bytea'::regtype)), '0') || ' + ' || (select count(*) * 25 from a),
         (select string_agg(format('x.%I', k.nm), ', ' order by k.n) from k), (select 'jsonb_build_array(' || string_agg(format('x.%I::text', k.nm), ', ' order by k.n) || ')' from k), (select array_agg(k.ty order by k.n) from k), exists(select 1 from v) $$;

/* ================= what the owner's copy holds back: private conversations and their files ================= */
-- 0307's walls had the messages of private chats, not the files sent with them: a file of a chat between two people was in the owner's copy. Whoever may
-- read a record in the system decides here too: company-wide channels; a department's room from the line the owner reads it from (0386, owner_after);
-- never a chat between two, a group, a manager's team group or the management rooms; nor a deleted message's file. The same for what only its two parties
-- read (team_msgs, 0328), what hangs on a confidential letter (corr_refs) or a hidden legal case (legal_invoice_lines), and a confidential directive.
-- Everything held back is counted. x = the row being asked about.
do $$ declare d text; p text[]; i int; begin
  select pg_get_functiondef(o.oid) into strict d from pg_proc o where o.pronamespace = 'public'::regnamespace and o.proname = 'export_wall';
  if position('owner_after' in d) = 0 then
    p := array[
      'if p_table = ''chat_channels'' then return ''kind = ''''channel''''''; end if;',
      'if p_table = ''chat_channels'' then return ''(kind = ''''channel'''' or (kind = ''''dept'''' and dept_id is not null))''; end if;
  if p_table = ''chat_posts'' then return ''exists(select 1 from public.chat_channels c where c.id = x.channel_id and (c.kind = ''''channel'''' or (c.kind = ''''dept'''' and c.dept_id is not null and x.id > c.owner_after)))''; end if;
  if p_table = ''chat_files'' then return ''exists(select 1 from public.chat_posts p join public.chat_channels c on c.id = p.channel_id where p.id = x.post_id and p.deleted_at is null and (c.kind = ''''channel'''' or (c.kind = ''''dept'''' and c.dept_id is not null and p.id > c.owner_after)))''; end if;
  if p_table in (''team_msgs'', ''team_msg_reads'') then return ''false''; end if;
  if p_table = ''corr_refs'' then return ''item_id in (select i.id from public.corr_items i where i.conf = ''''normal'''')''; end if;
  if p_table = ''exec_directives'' then return ''conf = ''''normal''''''; end if;
  if p_table = ''legal_invoice_lines'' then return ''invoice_id not in (select i.id from public.legal_invoices i where i.case_id in '' || hid || '' or i.matter_id in '' || hid || '')''; end if;',
      'if p_table in (''chat_posts'',''chat_reads'') then', 'if p_table = ''chat_reads'' then',
      'on c.id = p.channel_id where c.kind = ''''channel''''))''; end if;', 'on c.id = p.channel_id where p.deleted_at is null and (c.kind = ''''channel'''' or (c.kind = ''''dept'''' and c.dept_id is not null and p.id > c.owner_after))))''; end if;'];
    for i in 1..3 loop
      if (length(d) - length(replace(d, p[i * 2 - 1], ''))) <> length(p[i * 2 - 1]) then raise exception '0390: export_wall has changed (%)', i; end if;
      d := replace(d, p[i * 2 - 1], p[i * 2]);
    end loop;
    execute d;
  end if;
end $$;

/* ================= the copy in one call (the tests, older clients, the sample) ================= */
create or replace function public.company_export_data(p_company uuid, p_files boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare t record; s record; wall text; k7 int; held jsonb := '{}'; rows jsonb; names text[] := '{}'; vals jsonb[] := '{}'; n int := 0; tot int := 0; anyone boolean;
begin
  for t in select * from public.export_plan(p_company) p order by p.n loop
    n := n + 1; rows := '[]';
    anyone := pg_relation_size(('public.' || quote_ident(t.tbl))::regclass) > 0;   -- a file of no length holds nobody's rows: nothing to ask
    if anyone then execute format('select exists(select 1 from public.%I x where %s)', t.tbl, t.cond) into anyone; end if;
    if anyone then
      wall := public.export_wall(t.tbl, p_company);
      if wall is not null then
        execute format('select count(*) from public.%I x where %s and not coalesce((%s), false)', t.tbl, t.cond, wall) into k7;
        if k7 > 0 then held := held || jsonb_build_object(t.tbl, k7); end if;
        t.cond := t.cond || ' and (' || wall || ')';
      end if;
      select * into s from public.export_row_sql(t.tbl, p_company, p_files);
      execute format('select coalesce(jsonb_agg(to_jsonb(y)), ''[]'') from (select %s from public.%I x where %s) y', s.cols, t.tbl, t.cond) into rows;
      tot := tot + jsonb_array_length(rows);
    end if;
    names := names || t.tbl; vals := vals || rows;
  end loop;
  return jsonb_build_object('company_id', p_company, 'exported_at', now(), 'with_files', p_files, 'tables', (select jsonb_object_agg(z.nm, z.v) from unnest(names, vals) z(nm, v)), 'withheld', held, 'n_tables', n, 'n_rows', tot);
end $$;

/* ================= the copy in parts ================= */
create index if not exists chat_posts_company_id on public.chat_posts(company_id, id);   -- the one long table with a running number and no such index
create table if not exists public.export_starts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  by_user uuid not null,
  kind text not null check (kind in ('owner','platform')),
  with_files boolean not null,
  plan jsonb not null,                          -- [[table, which rows], …] worked out by the server at the start
  started_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '3 hours'
);
create index if not exists export_starts_company_id_fk on public.export_starts(company_id);
create index if not exists export_starts_expires on public.export_starts(expires_at);
alter table public.export_starts enable row level security;   -- no rule and no grant: the functions below only
revoke all on public.export_starts from public, anon, authenticated;
-- a company whose subscription ended still takes its data with it (as audit_log and export_file_grants)
do $$ declare d text; begin
  select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'ro_exempt';
  if position('export_starts' in d) = 0 then
    if position('export_file_grants,' in d) = 0 then raise exception '0390: ro_exempt has changed'; end if;
    execute replace(d, 'export_file_grants,', 'export_file_grants,export_starts,');
  end if;
end $$;
drop trigger if exists a0_view_guard on public.export_starts;
create trigger a0_view_guard before insert or update or delete on public.export_starts for each row execute function public.view_guard();

create or replace function public.export_begin(p_company uuid, p_files boolean, p_kind text) returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.export_starts;
begin
  delete from public.export_starts where expires_at < now();
  insert into public.export_starts(company_id, by_user, kind, with_files, plan) values (p_company, (select auth.uid()), p_kind, coalesce(p_files, false),
    (select jsonb_agg(jsonb_build_array(p.tbl, p.cond) order by p.n) from public.export_plan(p_company) p)) returning * into s;
  return jsonb_build_object('start', s.id, 'company_id', p_company, 'started_at', s.started_at, 'expires_at', s.expires_at, 'with_files', s.with_files, 'tables', (select jsonb_agg(e->0) from jsonb_array_elements(s.plan) e));
end $$;

create or replace function public.company_export_start(p_company uuid, p_files boolean default false) returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb;
begin
  if not public.has_role(p_company, array['owner']) then raise exception 'تصدير البيانات لمالك المنشأة فقط' using errcode = '42501'; end if;
  if (select count(*) from public.audit_log where actor = auth.uid() and action = 'export' and at > now() - interval '1 hour') >= 5 then
    raise exception 'حاولت التصدير كثيراً — انتظر ساعة ثم أعد المحاولة'; end if;
  d := public.export_begin(p_company, p_files, 'owner');
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data)
  values (p_company, auth.uid(), 'export', 'company', p_company::text, jsonb_build_object('files', coalesce(p_files, false), 'tables', jsonb_array_length(d->'tables'), 'parts', true));
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'export', null, p_company::text, case when p_files then 'مع المرفقات' else 'بدون المرفقات' end);
  return d;
end $$;

-- the steps of platform_company_export, the copy itself in parts
create or replace function public.platform_export_start(p_company uuid, p_reason text, p_files boolean default false) returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
  if not found then raise exception 'استُخدمت موافقة المالك لتصدير آخر؛ اطلب موافقة جديدة'; end if;
  insert into public.company_exports_log(company_ref, company_name, by_user, by_email, reason, with_files)
  values (c.id, c.name, auth.uid(), (select email from auth.users where id = auth.uid()),
          a.reason || ' · ' || coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'وافق المالك') || ' (' || coalesce(a.decided_name, '') || ')', coalesce(p_files, false));
  d := public.export_begin(p_company, p_files, 'platform');
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data)
  values (p_company, auth.uid(), 'export', 'company', p_company::text, jsonb_build_object('files', coalesce(p_files, false), 'by', 'waad', 'reason', a.reason, 'approval', a.id, 'tables', jsonb_array_length(d->'tables'), 'parts', true));
  perform public.access_add(p_company, auth.uid(), 'فريق وعد', 'export', null, p_company::text, left(a.reason, 150));
  if coalesce(p_files, false) then
    delete from public.export_file_grants where expires_at < now();
    k := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
    insert into public.export_file_grants(token_hash, company_id, by_user, expires_at)
    values (encode(sha256(convert_to(k, 'UTF8')), 'hex'), p_company, auth.uid(), now() + interval '4 hours');   -- the files are fetched after the last part
    d := d || jsonb_build_object('file_key', k);
  end if;
  return d || jsonb_build_object('company_name', c.name, 'company_code', c.code);
end $$;

-- one part: from the table p_at (1 = the first) after the key p_after, for about a second or four megabytes, whichever comes first (a look inside it: 3,000 rows or
-- 1.5 megabytes)
create or replace function public.company_export_part(p_start uuid, p_at int default 1, p_after jsonb default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.export_starts; t0 timestamptz := clock_timestamp(); i int := greatest(coalesce(p_at, 1), 1); aft jsonb := nullif(p_after, 'null'::jsonb); total int; tbl text; cond text; wall text; r record; q text; lim int := 500;
  held jsonb := '{}'; names text[] := '{}'; vals jsonb[] := '{}'; rows jsonb; got int; hid int; sz bigint; lastk jsonb; size bigint := 0; more boolean; t1 timestamptz; fence boolean;
begin
  select * into s from public.export_starts x where x.id = p_start and x.by_user = (select auth.uid());
  if s.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s.expires_at < now() then raise exception 'انتهت مهلة هذا التصدير: ابدأه من جديد' using errcode = '42501'; end if;
  if s.kind = 'owner' then
    if not coalesce(public.has_role(s.company_id, array['owner']), false) then raise exception 'تصدير البيانات لمالك المنشأة فقط' using errcode = '42501'; end if;
  else perform public.platform_need('export'); perform public.platform_guard(); end if;
  total := jsonb_array_length(s.plan);
  while i <= total and clock_timestamp() - t0 < interval '900 milliseconds' and size < 4500000 loop
    tbl := s.plan->(i - 1)->>0; cond := s.plan->(i - 1)->>1; more := false;
    if aft is null then   -- most tables hold nothing of one company: asked first, and a file of no length is not asked
      if coalesce(pg_relation_size(to_regclass('public.' || quote_ident(tbl))), 0) = 0 then i := i + 1; continue; end if;
      execute format('select exists(select 1 from public.%I x where %s)', tbl, cond) into more;
      if not more then i := i + 1; continue; end if;
    end if;
    select * into r from public.export_row_sql(tbl, s.company_id, s.with_files);
    if aft is null then
      execute format('select count(*), coalesce(sum(z.b), 0) from (select %s b from public.%I x where %s limit %s) z', r.heavy, tbl, cond, lim + 1) into got, sz;
      more := (got > lim or sz > 1500000) and r.pk is not null;   -- more than one look: by its key
    elsif r.pk is null or jsonb_typeof(aft) <> 'array' or jsonb_array_length(aft) <> cardinality(r.types) then raise exception 'الموضع غير صحيح' using errcode = '22023';
    else more := true; end if;
    wall := coalesce(public.export_wall(tbl, s.company_id), 'true');
    if not more then   -- the whole table in one look, in the order it was written
      execute format('select coalesce(jsonb_agg(to_jsonb(y) - ''ok 0390'') filter (where y."ok 0390"), ''[]''), count(*) filter (where not y."ok 0390") from (select %s, coalesce((%s), false) "ok 0390" from public.%I x where %s) y', r.cols, wall, tbl, cond) into rows, hid;
      size := size + sz; aft := null; i := i + 1;
    else
      t1 := clock_timestamp(); fence := false;   -- without such an index: the rows of the company first, while they are few
      if not r.fast then execute format('select count(*) <= 20000 from (select 1 from public.%I x where %s limit 20001) z', tbl, cond) into fence; end if;
      q := format('select coalesce(jsonb_agg(to_jsonb(y) - array[''ok 0390'',''k 0390'',''n 0390'',''s 0390''] order by y."n 0390") filter (where y."ok 0390"), ''[]''), count(*) filter (where not y."ok 0390"), count(*), (array_agg(y."k 0390" order by y."n 0390" desc))[1], coalesce(max(y."s 0390"), 0)
          from (select %1$s, coalesce((%2$s), false) "ok 0390", %3$s "k 0390", x."n 0390", x."s 0390" from (
            select x.*, row_number() over w "n 0390", sum(%4$s) over w "s 0390" from (select * from (select * from public.%5$I x where %6$s%10$s) x where true%7$s order by %8$s limit %9$s) x window w as (order by %8$s rows unbounded preceding)) x
            where x."n 0390" = 1 or x."s 0390" <= 1500000) y', r.cols, wall, r.keys, r.heavy, tbl, cond,
          case when aft is null then '' else format(' and (%s) > (%s)', r.pk, (select string_agg(format('%L::%s', a.v, r.types[a.n]), ', ' order by a.n) from jsonb_array_elements_text(aft) with ordinality a(v, n))) end, r.pk, lim, case when fence then ' offset 0' else '' end);
      execute q into rows, hid, got, lastk, sz;
      size := size + sz;
      if got = 0 then aft := null; i := i + 1; else aft := lastk; end if;
      -- a quick table is read in longer looks, a slow one in shorter
      lim := case when clock_timestamp() - t1 < interval '150 milliseconds' then least(lim * 2, 3000) when clock_timestamp() - t1 > interval '500 milliseconds' then greatest(lim / 2, 100) else lim end;
    end if;
    if hid > 0 then held := held || jsonb_build_object(tbl, coalesce((held->>tbl)::int, 0) + hid); end if;
    if jsonb_array_length(rows) > 0 then names := names || tbl; vals := vals || rows; end if;
  end loop;
  return jsonb_build_object('parts', coalesce((select jsonb_agg(jsonb_build_array(z.nm, z.v) order by z.n) from unnest(names, vals) with ordinality z(nm, v, n)), '[]'), 'withheld', held,
    'next', case when i <= total then jsonb_build_object('at', i, 'after', aft) end, 'done', least(i - 1, total), 'of', total, 'at', clock_timestamp());
end $$;

revoke all on function public.audit_conf(text, text, jsonb), public.audit_open(text, text, jsonb), public.audit_fact(text, text, jsonb), public.audit_seen(text, text, jsonb) from public, anon, authenticated;
grant execute on function public.audit_open(text, text, jsonb) to authenticated;   -- inside the rule on audit_log: yes or no about the caller's own reading
revoke all on function public.export_plan(uuid), public.export_row_sql(text, uuid, boolean), public.company_export_data(uuid, boolean), public.export_begin(uuid, boolean, text) from public, anon, authenticated;
revoke all on function public.company_export_start(uuid, boolean), public.platform_export_start(uuid, text, boolean), public.company_export_part(uuid, int, jsonb) from public, anon, authenticated;
grant execute on function public.company_export_start(uuid, boolean), public.platform_export_start(uuid, text, boolean), public.company_export_part(uuid, int, jsonb) to authenticated;
drop function public.zz_p390(text, text, text, int);
