-- 0161 «الأرشيف» for every department: finished records are gathered automatically on the archive page (former employees, approved
-- payrolls, void or past-year invoices, closed orders, finished projects, ended contracts…), customers, suppliers and items are archived
-- by hand with the existing `active` flag (restore any time), and each department keeps its own archived documents in any common format
-- (PDF, Word, Excel, PowerPoint, images, text, CSV, OpenDocument) — only the people of that department see them.
create or replace function public.archive_can(p_company uuid, p_section text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(case p_section
    when 'hr' then public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_cdocs')
    when 'finance' then public.fin_can(p_company, 'je')
    when 'sales' then public.fin_can(p_company, 'sales')
    when 'purch' then public.fin_can(p_company, 'purch')
    when 'stock' then public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'items')
    when 'proj' then public.fin_can(p_company, 'proj')
    when 'admin' then public.has_role(p_company, array['owner','admin'])
    else false end, false)
$$;

create table if not exists public.archive_docs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  section text not null check (section in ('hr','finance','sales','purch','stock','proj','admin')),
  title text not null check (length(btrim(title)) between 2 and 150),
  doc_date date,
  ref text check (ref is null or length(ref) <= 60),
  note text check (note is null or length(note) <= 500),
  employee_id uuid references public.employees(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  file_name text not null check (length(file_name) between 1 and 200),
  mime text not null check (mime in ('application/pdf','image/jpeg','image/png','image/webp','image/gif',
    'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'text/csv','text/plain','application/rtf','application/vnd.oasis.opendocument.text','application/vnd.oasis.opendocument.spreadsheet')),
  size int not null check (size between 1 and 5242880),
  data text not null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists archive_docs_co on public.archive_docs(company_id, section, created_at desc);
create index if not exists archive_docs_emp on public.archive_docs(employee_id);
create index if not exists archive_docs_party on public.archive_docs(party_id);
alter table public.archive_docs enable row level security;
revoke all on public.archive_docs from anon;
grant select, insert, delete on public.archive_docs to authenticated;
drop policy if exists archive_docs_read on public.archive_docs;
create policy archive_docs_read on public.archive_docs for select using (public.archive_can(company_id, section));
drop policy if exists archive_docs_add on public.archive_docs;
create policy archive_docs_add on public.archive_docs for insert with check (public.archive_can(company_id, section) and created_by = (select auth.uid())
  and (employee_id is null or exists (select 1 from public.employees e where e.id = employee_id and e.company_id = archive_docs.company_id))
  and (party_id is null or exists (select 1 from public.parties p where p.id = party_id and p.company_id = archive_docs.company_id)));
-- an archive is kept: only the owner or an admin removes a document
drop policy if exists archive_docs_del on public.archive_docs;
create policy archive_docs_del on public.archive_docs for delete using (public.has_role(company_id, array['owner','admin']));
drop trigger if exists files_quota on public.archive_docs;
create trigger files_quota before insert on public.archive_docs for each row execute function public.files_quota_guard();
drop trigger if exists audit_archive_docs on public.archive_docs;
create trigger audit_archive_docs after insert or delete on public.archive_docs for each row execute function public.audit_trigger();

-- the company's file space counts the archive too
create or replace function public.company_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(size), 0)::bigint from (select company_id, size from public.request_attachments union all select company_id, size from public.travel_files union all select company_id, size from public.candidate_files union all select company_id, size from public.contract_files union all select company_id, size from public.document_files union all select company_id, size from public.custody_files union all select company_id, size from public.company_document_files union all select company_id, size from public.vehicle_files union all select company_id, size from public.purchase_bill_files union all select company_id, size from public.supplier_inbox_files union all select company_id, size from public.agreement_files union all select company_id, size from public.archive_docs) f where f.company_id = p_company
$$;
revoke all on function public.company_files_bytes(uuid) from public, anon, authenticated;
revoke all on function public.archive_can(uuid, text) from public, anon;
grant execute on function public.archive_can(uuid, text) to authenticated;
notify pgrst, 'reload schema';
