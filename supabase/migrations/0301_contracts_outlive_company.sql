-- 0301: paper contracts outlive the company (owner's decision 2026-12-20). A signed contract is a legal record of Waad's own
-- business: deleting a company for good (0101/0104 purge) must not delete its contracts or their scans. The contract keeps a
-- snapshot of the company's name; the admin site lists the contracts of deleted companies, read-only.

alter table public.platform_contracts drop constraint if exists platform_contracts_company_id_fkey;
alter table public.platform_contract_files drop constraint if exists platform_contract_files_company_id_fkey;
alter table public.platform_contracts add column if not exists company_name text;

update public.platform_contracts k set company_name = c.name
  from public.companies c where c.id = k.company_id and k.company_name is null;

-- keep the snapshot current while the company exists
create or replace function public.platform_contract_name() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.company_name is null or tg_op = 'INSERT' then
    new.company_name := coalesce((select c.name from public.companies c where c.id = new.company_id), new.company_name);
  end if;
  return new;
end $$;
revoke all on function public.platform_contract_name() from public, anon, authenticated;
drop trigger if exists aa_contract_name on public.platform_contracts;
create trigger aa_contract_name before insert or update on public.platform_contracts for each row execute function public.platform_contract_name();

-- contracts whose company no longer exists (newest first), with their scans
create or replace function public.platform_contracts_archived() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('company_id', k.company_id, 'name', k.company_name, 'id', k.id, 'contract_no', k.contract_no,
            'kind', k.kind, 'signed_on', k.signed_on, 'starts_on', k.starts_on, 'ends_on', k.ends_on, 'note', k.note,
            'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'file_name', f.file_name, 'mime', f.mime, 'size', f.size) order by f.created_at)
                               from public.platform_contract_files f where f.contract_id = k.id), '[]'))
            order by k.starts_on desc, k.created_at desc)
          from public.platform_contracts k where not exists (select 1 from public.companies c where c.id = k.company_id)), '[]');
end $$;
revoke all on function public.platform_contracts_archived() from public, anon;
grant execute on function public.platform_contracts_archived() to authenticated;
