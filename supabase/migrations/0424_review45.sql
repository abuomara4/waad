-- 0424: from the 45-point review of 2027-01-02.
-- 1) what Waad's own team notes about a subscriber stood in the subscription's row, which every member of that company may read. It moves to a table of its own.
create table if not exists public.platform_sub_notes (co uuid primary key references public.companies(id) on delete cascade, note text not null check (length(note) <= 4000), at timestamptz not null default now());
alter table public.platform_sub_notes enable row level security;
revoke all on public.platform_sub_notes from anon, authenticated;
drop trigger if exists a0_view_guard on public.platform_sub_notes; create trigger a0_view_guard before insert or update or delete on public.platform_sub_notes for each row execute function public.view_guard();
insert into public.platform_sub_notes(co, note) select s.company_id, left(s.note, 4000) from public.company_subscriptions s join public.companies c on c.id = s.company_id where nullif(trim(s.note), '') is not null and c.sandbox_of is null on conflict (co) do nothing;
update public.company_subscriptions s set note = null where s.note is not null and exists (select 1 from public.platform_sub_notes n where n.co = s.company_id);
do $$ declare d text; n text; begin
  select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'platform_set_subscription';
  if d not like '%platform_sub_notes%' then
    n := replace(replace(d, 'nullif(trim(p_note), '''')', 'null'), 'note = excluded.note,', 'note = null,');
    n := regexp_replace(n, 'end \$function\$\s*$', E'  if nullif(trim(p_note), '''') is null then delete from public.platform_sub_notes where co = p_company;\n  else insert into public.platform_sub_notes(co, note) values (p_company, left(trim(p_note), 4000)) on conflict (co) do update set note = excluded.note, at = now(); end if;\nend $function$');
    if n not like '%platform_sub_notes%' or n like '%excluded.note,%sub_ends%' then raise exception '0424: platform_set_subscription not patched'; end if; execute n; end if;
  select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'platform_companies';
  if d not like '%platform_sub_notes%' then
    n := replace(d, 's.max_users, s.note,', 's.max_users, coalesce((select w.note from public.platform_sub_notes w where w.co = c.id), s.note),');
    if n = d then raise exception '0424: platform_companies not patched'; end if; execute n; end if;
end $$;

-- 2) a program is never an attachment, whatever its type claims to be («invoice.pdf.exe»): every table that keeps files refuses it
create or replace function public.file_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if new.file_name ~* '\.(exe|com|bat|cmd|scr|pif|msi|msp|cpl|dll|lnk|hta|js|jse|vbs|vbe|wsf|wsh|ps1|psm1|jar|apk|app|sh|reg)[\s.]*$' then
    raise exception 'هذا النوع من الملفات غير مسموح: %', left(new.file_name, 120) using errcode = '22023'; end if;
  return new;
end $$;
revoke all on function public.file_guard() from public, anon, authenticated;
do $$ declare t text; begin
  for t in select c.relname from pg_class c join pg_attribute a on a.attrelid = c.oid where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attname = 'file_name' and not a.attisdropped loop
    execute format('drop trigger if exists b0_file_guard on public.%I; create trigger b0_file_guard before insert or update of file_name on public.%I for each row execute function public.file_guard()', t, t);
  end loop; end $$;
