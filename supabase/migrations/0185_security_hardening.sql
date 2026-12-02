-- 0185 — security review of the 2026-12-02 additions.
--  1. Project documents accept only ordinary file types. A stored HTML or SVG opened from a blob would run inside the system with
--     the viewer's session; the app now downloads anything that is not a PDF or a picture (core.js openAttachment), and the database
--     refuses those types outright. Rows already stored are left as they are (NOT VALID), new ones are checked.
--  2. Every table that carries both company_id and party_id: the customer / supplier must belong to the same company. Each screen
--     and function already reads parties through RLS, but a document pointing at another company's party would let functions that
--     read the party as the system (invoice print, e-invoice XML, portals) show that other company's customer.
alter table public.project_docs drop constraint if exists project_docs_mime_check;
alter table public.project_docs add constraint project_docs_mime_check check (mime is null or mime in (
  'application/pdf','image/jpeg','image/png','image/webp','image/gif',
  'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'text/csv','text/plain','application/zip','application/x-zip-compressed','application/octet-stream',
  'image/vnd.dwg','application/acad','application/x-dwg','image/vnd.dxf','application/dxf')) not valid;

create or replace function public.party_company_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.party_id is not null and not exists(select 1 from public.parties p where p.id = new.party_id and p.company_id = new.company_id) then
    raise exception 'العميل أو المورد لا يخص هذه المنشأة' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.party_company_guard() from public, anon, authenticated;
do $$ declare t text;
begin
  for t in select c1.table_name from information_schema.columns c1 join information_schema.columns c2 on c2.table_schema = c1.table_schema and c2.table_name = c1.table_name and c2.column_name = 'company_id'
            join information_schema.tables tb on tb.table_schema = c1.table_schema and tb.table_name = c1.table_name and tb.table_type = 'BASE TABLE'
           where c1.table_schema = 'public' and c1.column_name = 'party_id' and c1.table_name <> 'parties' loop
    execute format('drop trigger if exists party_company_guard on public.%I', t);
    execute format('create trigger party_company_guard before insert or update of party_id, company_id on public.%I for each row execute function public.party_company_guard()', t);
  end loop;
end $$;
notify pgrst, 'reload schema';
