-- 0205 — the admin site's «أرقام النظام»: the file store (0198) next to the database, and every company's share (owner, 2026-12-05:
-- «each company, how much storage it uses»). Sizes and counts only: never a file, a file name or a path. All 14 file tables
-- (public.file_tables()), split into what already lives in Storage and what still waits in the database.
alter table public.platform_settings add column if not exists storage_limit_mb int not null default 1024 check (storage_limit_mb > 0);   -- Supabase free plan: 1 GB

create or replace function public.platform_storage() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t text; parts text := '';
begin
  perform public.platform_guard();
  foreach t in array public.file_tables() loop
    parts := parts || case when parts = '' then '' else ' union all ' end
      || format('select company_id, coalesce(size, 0)::bigint size, (path is not null) stored, (data is not null and path is null) waiting from public.%I where data is not null or path is not null', t);
  end loop;
  return (execute_storage_summary(parts));
end $$;

-- the figures from the union of the file tables (internal)
create or replace function public.execute_storage_summary(p_union text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  execute format($q$
    with f as (%s),
    per as (select company_id, count(*) n, sum(size) bytes, sum(size) filter (where stored) stored_bytes, count(*) filter (where waiting) waiting from f group by company_id)
    select jsonb_build_object(
      'db_bytes', pg_database_size(current_database()), 'limit_mb', (select db_limit_mb from public.platform_settings limit 1),
      'storage_limit_mb', (select storage_limit_mb from public.platform_settings limit 1),
      'files_bytes', coalesce((select sum(size) from f), 0), 'stored_bytes', coalesce((select sum(size) from f where stored), 0),
      'files_n', (select count(*) from f), 'waiting', (select count(*) from f where waiting),
      'companies', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'quota', s.max_file_mb, 'n', p.n, 'bytes', p.bytes, 'stored', coalesce(p.stored_bytes, 0), 'waiting', p.waiting,
                                                         'extra_gb', s.extra_storage_gb, 'plan_gb', (select storage_gb from public.platform_plans pl where pl.id = s.plan_id))
                                     order by p.bytes desc nulls last)
                            from per p join public.companies c on c.id = p.company_id left join public.company_subscriptions s on s.company_id = c.id), '[]'))
  $q$, p_union) into r;
  return r;
end $$;
revoke all on function public.execute_storage_summary(text) from public, anon, authenticated;
revoke all on function public.platform_storage() from public, anon;
grant execute on function public.platform_storage() to authenticated;
notify pgrst, 'reload schema';
