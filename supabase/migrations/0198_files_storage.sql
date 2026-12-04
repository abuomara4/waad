-- 0198 — attachments out of the database into Supabase Storage (owner's request 2026-12-04: the free database is 500 MB and files
-- fill it fastest; Storage has its own allowance). A file is still saved as before (base64 in its table, so nothing is lost if a move
-- fails); the Edge Function «files» then copies it to the private bucket «files» at <company>/<table>/<row id>, sets `path` and
-- clears `data` (file_move_done). Reads go through a signed link valid for a minute, given only to someone who can see the row with
-- their own login. Old files are moved little by little by the same function (sweep, called by the notify job). A deleted row leaves
-- its path in file_trash and the function removes the object (gc) — so a company deleted by the platform leaves no files behind.
-- No storage.objects policy is created: only the function's server key reaches the bucket. Sizes keep counting in the company's
-- allowance (company_files_bytes sums `size`, which stays).

create table if not exists public.file_trash (path text primary key, at timestamptz not null default now());
alter table public.file_trash enable row level security;
revoke all on public.file_trash from public, anon, authenticated;
create or replace function public.file_trash_add() returns trigger language plpgsql security definer set search_path = public as $$
begin insert into public.file_trash(path) values (old.path) on conflict do nothing; return old; end $$;
revoke all on function public.file_trash_add() from public, anon, authenticated;

create or replace function public.file_tables() returns text[] language sql immutable as $$
  select array['agreement_files','archive_docs','candidate_files','company_document_files','contract_files','custody_files','document_files',
               'project_docs','purchase_bill_files','request_attachments','supplier_inbox_files','travel_files','vehicle_files','mail_applications']
$$;

do $$
declare t text;
begin
  foreach t in array public.file_tables() loop
    execute format('alter table public.%I add column if not exists path text', t);
    execute format('alter table public.%I alter column data drop not null', t);
    execute format('create unique index if not exists %I on public.%I(path) where path is not null', t || '_path', t);
    execute format('create index if not exists %I on public.%I(id) where data is not null', t || '_to_move', t);
    execute format('drop trigger if exists file_trash on public.%I', t);
    execute format('create trigger file_trash after delete on public.%I for each row when (old.path is not null) execute function public.file_trash_add()', t);
  end loop;
end $$;

-- the private bucket (on Supabase only; the test database has no storage schema)
do $$ begin
  if exists(select 1 from information_schema.tables where table_schema = 'storage' and table_name = 'buckets') then
    insert into storage.buckets(id, name, public) values ('files', 'files', false) on conflict (id) do nothing;
  end if;
exception when others then raise notice 'bucket not created here: the files function creates it on first use';   -- never stops the deploy
end $$;

-- for the function's server key only: the next files to move (oldest first, a few MB a call) …
create or replace function public.file_move_batch(p_limit int default 20, p_max_bytes bigint default 15728640) returns table(tbl text, id uuid, company_id uuid, mime text, size bigint, data text)
language plpgsql security definer set search_path = public as $$
declare t text; r record; total bigint := 0; n int := 0;
begin
  foreach t in array public.file_tables() loop
    for r in execute format('select id, company_id, mime, size::bigint, data from public.%I where data is not null and path is null order by id limit %s', t, greatest(least(p_limit, 50), 1)) loop
      exit when n >= p_limit or (n > 0 and total + r.size > p_max_bytes);
      tbl := t; id := r.id; company_id := r.company_id; mime := r.mime; size := r.size; data := r.data; return next;
      n := n + 1; total := total + coalesce(r.size, 0);
    end loop;
    exit when n >= p_limit;
  end loop;
end $$;
-- … one row's file, when the caller (any login that can see the row) asks to move it now
create or replace function public.file_move_one(p_table text, p_id uuid) returns table(company_id uuid, mime text, data text)
language plpgsql security definer set search_path = public as $$
begin
  if not p_table = any(public.file_tables()) then raise exception 'bad table'; end if;
  return query execute format('select company_id, mime, data from public.%I where id = $1 and data is not null and path is null', p_table) using p_id;
end $$;
-- the object is stored: point the row at it and drop the copy in the database
create or replace function public.file_move_done(p_table text, p_id uuid, p_path text) returns boolean
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not p_table = any(public.file_tables()) then raise exception 'bad table'; end if;
  execute format('update public.%I set path = $1, data = null where id = $2 and path is null and data is not null', p_table) using p_path, p_id;
  get diagnostics n = row_count; return n = 1;
end $$;
create or replace function public.file_trash_take(p_limit int default 200) returns setof text
language sql security definer set search_path = public as $$
  delete from public.file_trash where path in (select path from public.file_trash order by at limit greatest(least(p_limit, 1000), 1)) returning path
$$;
create or replace function public.file_trash_back(p_paths text[]) returns void language sql security definer set search_path = public as $$
  insert into public.file_trash(path) select unnest(p_paths) on conflict do nothing
$$;
-- the key the notify job sends with «sweep» (read from the database with the job's own database secret), so nobody outside can run
-- the sweep again and again and use up the free function calls
create table if not exists public.file_sweep_key (k text primary key default encode(gen_random_bytes(24), 'hex'));
insert into public.file_sweep_key select where not exists(select 1 from public.file_sweep_key);
alter table public.file_sweep_key enable row level security;
revoke all on public.file_sweep_key from public, anon, authenticated;
create or replace function public.file_sweep_ok(p_key text) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.file_sweep_key where k = p_key)
$$;
revoke all on function public.file_sweep_ok(text) from public, anon, authenticated;
grant execute on function public.file_sweep_ok(text) to service_role;

-- how many files still wait in the database (admin «أرقام النظام» and the job's log)
create or replace function public.files_waiting() returns bigint language plpgsql stable security definer set search_path = public as $$
declare t text; n bigint := 0; k bigint;
begin
  foreach t in array public.file_tables() loop execute format('select count(*) from public.%I where data is not null and path is null', t) into k; n := n + k; end loop;
  return n;
end $$;

-- a CV of the recruitment mailbox still counts once it lives in Storage
create or replace function public.company_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(size), 0)::bigint from (select company_id, size from public.request_attachments union all select company_id, size from public.travel_files union all select company_id, size from public.candidate_files union all select company_id, size from public.contract_files union all select company_id, size from public.document_files union all select company_id, size from public.custody_files union all select company_id, size from public.company_document_files union all select company_id, size from public.vehicle_files union all select company_id, size from public.purchase_bill_files union all select company_id, size from public.supplier_inbox_files union all select company_id, size from public.agreement_files union all select company_id, size from public.archive_docs union all select company_id, size from public.project_docs
    union all select company_id, size from public.mail_applications where data is not null or path is not null) f where f.company_id = p_company
$$;
revoke all on function public.company_files_bytes(uuid) from public, anon, authenticated;

revoke all on function public.file_tables(), public.file_move_batch(int, bigint), public.file_move_one(text, uuid), public.file_move_done(text, uuid, text),
  public.file_trash_take(int), public.file_trash_back(text[]), public.files_waiting() from public, anon, authenticated;
grant execute on function public.file_move_batch(int, bigint), public.file_move_one(text, uuid), public.file_move_done(text, uuid, text),
  public.file_trash_take(int), public.file_trash_back(text[]), public.files_waiting() to service_role;
notify pgrst, 'reload schema';
