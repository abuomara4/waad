-- 0300 — paper contracts (owner's decision 2026-12-19): a new company stays «pending» (0068) until the Waad team approves it in the
-- admin site; the owner signs a PAPER contract with each client on site. The team records it as subscription metadata: number, signing
-- date, start and end, and the signed scan (PDF or picture). Platform admins only: RLS on, no company member ever reads these rows.
-- History: a renewal is a new row; nothing here is ever deleted by a function (a correction edits the row and records who and when).
-- The scan follows the attachment store (0198/0258/0270): saved in its row, then moved by the «files» function to the private bucket
-- «files» (no storage policy: only signed one-minute links, given to whoever can SELECT the row = platform admins). It does not count
-- against the company's file allowance (not in company_files_bytes, no files_quota trigger).
-- One month before a contract ends the team is told by the notify job (contract_alerts_due / contract_alert_sent, server only),
-- and the admin site lists «عقود تنتهي خلال 30 يوما».

create table if not exists public.platform_contracts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  contract_no text not null check (length(trim(contract_no)) between 1 and 60),
  kind text not null default 'subscription' check (kind in ('trial', 'subscription')),
  signed_on date,
  starts_on date not null,
  ends_on date,
  note text check (note is null or length(note) <= 500),
  alerted_end date,                       -- the end date the team was already alerted about (a changed end date alerts again)
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  check (ends_on is null or ends_on >= starts_on),
  unique (company_id, contract_no)
);
create index if not exists platform_contracts_co on public.platform_contracts(company_id, starts_on desc, created_at desc);
alter table public.platform_contracts enable row level security;
revoke all on public.platform_contracts from public, anon, authenticated;

create table if not exists public.platform_contract_files (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  contract_id uuid not null references public.platform_contracts(id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 200),
  mime text,
  data text,
  path text,
  size bigint,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists platform_contract_files_c on public.platform_contract_files(contract_id);
create index if not exists platform_contract_files_co on public.platform_contract_files(company_id);
alter table public.platform_contract_files enable row level security;
revoke all on public.platform_contract_files from public, anon, authenticated;
grant select on public.platform_contract_files to authenticated;   -- the files function reads the row with the caller's login
drop policy if exists platform_contract_files_read on public.platform_contract_files;
create policy platform_contract_files_read on public.platform_contract_files for select using ((select public.is_platform_admin()));

-- the file store knows the new table (0291 list + platform_contract_files; 10 MB a scan)
create or replace function public.file_tables() returns text[] language sql immutable as $$
  select array['agreement_files','archive_docs','candidate_files','company_document_files','contract_files','custody_files','document_files',
               'project_docs','purchase_bill_files','request_attachments','supplier_inbox_files','travel_files','vehicle_files','mail_applications','gov_docs','law_firm_files',
               'supplier_files','it_files',
               'legal_files',
               'platform_contract_files']
$$;
create or replace function public.file_max_bytes(p_table text) returns bigint language sql immutable set search_path = public as $$
  select case p_table when 'candidate_files' then 3145728 when 'mail_applications' then 3145728
                      when 'gov_docs' then 15728640 when 'law_firm_files' then 15728640 when 'legal_files' then 15728640
                      when 'platform_contract_files' then 10485760 else 5242880 end::bigint
$$;
revoke all on function public.file_max_bytes(text) from public, anon, authenticated;
drop trigger if exists aa_file_size on public.platform_contract_files;
create trigger aa_file_size before insert or update of data, size, path on public.platform_contract_files for each row execute function public.file_size_guard();
drop trigger if exists zz_file_path_guard on public.platform_contract_files;
create trigger zz_file_path_guard before insert or update of path on public.platform_contract_files for each row execute function public.file_path_guard();
drop trigger if exists file_trash on public.platform_contract_files;
create trigger file_trash after delete on public.platform_contract_files for each row when (old.path is not null) execute function public.file_trash_add();
-- the read-only guard (0294) on every company table; the Waad team passes it
drop trigger if exists a0_ro_guard on public.platform_contracts;
create trigger a0_ro_guard before insert or update or delete on public.platform_contracts for each row execute function public.ro_guard();
drop trigger if exists a0_ro_guard on public.platform_contract_files;
create trigger a0_ro_guard before insert or update or delete on public.platform_contract_files for each row execute function public.ro_guard();

/* ---------- the admin site ---------- */
-- add (p_id null: a first or renewed contract, a new row) or correct a contract; the end is a date or a number of months
create or replace function public.platform_contract_save(p_id uuid, p_company uuid, p_no text, p_kind text, p_signed date, p_start date, p_end date, p_months integer, p_note text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_end date := p_end; v_id uuid;
begin
  perform public.platform_need('subs');
  perform public.platform_guard();
  if nullif(trim(p_no), '') is null then raise exception 'اكتب رقم العقد'; end if;
  if p_start is null then raise exception 'اكتب تاريخ بداية العقد'; end if;
  if coalesce(p_kind, 'subscription') not in ('trial', 'subscription') then raise exception 'نوع العقد غير معروف'; end if;
  if p_months is not null and (p_months < 1 or p_months > 120) then raise exception 'مدة العقد من شهر إلى ١٢٠ شهرا'; end if;
  if v_end is null and p_months is not null then v_end := (p_start + make_interval(months => p_months) - interval '1 day')::date; end if;
  if v_end is not null and v_end < p_start then raise exception 'نهاية العقد قبل بدايته'; end if;
  if p_signed is not null and p_signed > (now() at time zone 'Asia/Riyadh')::date then raise exception 'تاريخ التوقيع في المستقبل'; end if;
  if p_id is null then
    if not exists(select 1 from public.companies where id = p_company) then raise exception 'المنشأة غير موجودة'; end if;
    insert into public.platform_contracts(company_id, contract_no, kind, signed_on, starts_on, ends_on, note)
    values (p_company, trim(p_no), coalesce(p_kind, 'subscription'), p_signed, p_start, v_end, nullif(trim(p_note), ''))
    returning id into v_id;
  else
    update public.platform_contracts
       set contract_no = trim(p_no), kind = coalesce(p_kind, kind), signed_on = p_signed, starts_on = p_start, ends_on = v_end,
           note = nullif(trim(p_note), ''), updated_by = auth.uid(), updated_at = now()
     where id = p_id and company_id = p_company
    returning id into v_id;
    if v_id is null then raise exception 'العقد غير موجود'; end if;
  end if;
  return v_id;
exception when unique_violation then raise exception 'رقم العقد مسجل لهذه المنشأة من قبل';
end $$;

-- the signed scan of a contract (PDF or picture); then the app asks the files function to move it to the private bucket
create or replace function public.platform_contract_file_add(p_contract uuid, p_name text, p_mime text, p_data text) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.platform_contracts; v_id uuid;
begin
  perform public.platform_need('subs');
  perform public.platform_guard();
  select * into c from public.platform_contracts where id = p_contract;
  if not found then raise exception 'العقد غير موجود'; end if;
  if coalesce(lower(p_mime), '') !~ '^(application/pdf|image/(jpeg|png|webp))$' then raise exception 'ارفع العقد الموقّع بصيغة PDF أو صورة'; end if;
  if nullif(p_data, '') is null then raise exception 'اختر الملف'; end if;
  insert into public.platform_contract_files(company_id, contract_id, file_name, mime, data)
  values (c.company_id, c.id, left(coalesce(nullif(trim(p_name), ''), 'contract'), 200), lower(p_mime), p_data) returning id into v_id;
  return v_id;
end $$;

-- one company's contracts, newest first, with their scans (names and sizes only)
create or replace function public.platform_contracts_of(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'contract_no', k.contract_no, 'kind', k.kind, 'signed_on', k.signed_on, 'starts_on', k.starts_on,
            'ends_on', k.ends_on, 'note', k.note, 'created_at', k.created_at, 'updated_at', k.updated_at,
            'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'file_name', f.file_name, 'mime', f.mime, 'size', f.size, 'at', f.created_at) order by f.created_at)
                               from public.platform_contract_files f where f.contract_id = k.id), '[]'))
            order by k.starts_on desc, k.created_at desc)
          from public.platform_contracts k where k.company_id = p_company), '[]');
end $$;

-- the current (latest) contract of every company that has one, for the list badge and the «ending within 30 days» list
create or replace function public.platform_contracts_current()
returns table(company_id uuid, contract_id uuid, contract_no text, signed_on date, starts_on date, ends_on date, files bigint, contracts bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return query
    select distinct on (k.company_id) k.company_id, k.id, k.contract_no, k.signed_on, k.starts_on, k.ends_on,
           (select count(*) from public.platform_contract_files f where f.contract_id = k.id),
           (select count(*) from public.platform_contracts x where x.company_id = k.company_id)
      from public.platform_contracts k order by k.company_id, k.starts_on desc, k.created_at desc;
end $$;

revoke all on function public.platform_contract_save(uuid, uuid, text, text, date, date, date, integer, text), public.platform_contract_file_add(uuid, text, text, text),
  public.platform_contracts_of(uuid), public.platform_contracts_current() from public, anon;
grant execute on function public.platform_contract_save(uuid, uuid, text, text, date, date, date, integer, text), public.platform_contract_file_add(uuid, text, text, text),
  public.platform_contracts_of(uuid), public.platform_contracts_current() to authenticated;

/* ---------- the notify job (server only): a month before a contract's end ---------- */
create or replace function public.contract_alerts_due() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', c.name, 'contract_no', x.contract_no, 'ends_on', x.ends_on) order by x.ends_on), '[]')
    from (select distinct on (k.company_id) k.* from public.platform_contracts k order by k.company_id, k.starts_on desc, k.created_at desc) x
    join public.companies c on c.id = x.company_id
   where x.ends_on is not null and x.ends_on between (now() at time zone 'Asia/Riyadh')::date and (now() at time zone 'Asia/Riyadh')::date + 30
     and x.alerted_end is distinct from x.ends_on
$$;
create or replace function public.contract_alert_sent(p_id uuid) returns void
language sql security definer set search_path = public as $$
  update public.platform_contracts set alerted_end = ends_on where id = p_id
$$;
revoke all on function public.contract_alerts_due(), public.contract_alert_sent(uuid) from public, anon, authenticated;

/* ---------- the company's owner sees its own current contract (number and dates only, read-only) ---------- */
create or replace function public.my_contract(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when coalesce(public.has_role(p_company, array['owner']), false) then
    (select jsonb_build_object('contract_no', k.contract_no, 'signed_on', k.signed_on, 'starts_on', k.starts_on, 'ends_on', k.ends_on)
       from public.platform_contracts k where k.company_id = p_company order by k.starts_on desc, k.created_at desc limit 1) end
$$;
revoke all on function public.my_contract(uuid) from public, anon;
grant execute on function public.my_contract(uuid) to authenticated;
