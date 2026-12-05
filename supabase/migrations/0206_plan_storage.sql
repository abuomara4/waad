-- 0206 — file space by plan (owner's decision 2026-12-05): أساس 25 GB, نمو 50 GB, ريادة 100 GB, مؤسسات by agreement; a trial keeps
-- the 100 MB of 0186. Extra space is chosen at subscription in steps of 50 GB at 49 SAR a month each (490 a year), incl. VAT
-- (company_subscriptions.extra_storage_gb, set by the team with platform_storage_extra_set when the payment is recorded). Subscribing to a plan (platform_record_payment sets plan_id) raises the company's file limit to its plan's space,
-- never lowering a larger limit the Waad team gave it; more space for one company = the team raises its limit («تحديد» in
-- «أرقام النظام»), and the owner asks for it from company settings. The limit is enforced by files_quota_guard (0127).
alter table public.platform_plans add column if not exists storage_gb int check (storage_gb is null or storage_gb between 1 and 100000);
update public.platform_plans set storage_gb = case tier when 'asas' then 25 when 'numow' then 50 when 'riyada' then 100 end where tier in ('asas', 'numow', 'riyada');

alter table public.company_subscriptions add column if not exists extra_storage_gb int not null default 0 check (extra_storage_gb >= 0 and extra_storage_gb % 50 = 0 and extra_storage_gb <= 10000);
create or replace function public.subscription_storage_by_plan() returns trigger language plpgsql security definer set search_path = public as $$
declare g int;
begin
  if (new.plan_id is not null and new.plan_id is distinct from old.plan_id) or new.extra_storage_gb is distinct from old.extra_storage_gb then
    select storage_gb into g from public.platform_plans where id = new.plan_id;
    if g is not null or new.extra_storage_gb > 0 then
      new.max_file_mb := case when new.extra_storage_gb is distinct from old.extra_storage_gb then (coalesce(g, 0) + new.extra_storage_gb) * 1024   -- the team changed the extra: exactly plan + extra
                              else greatest(coalesce(new.max_file_mb, 0), (coalesce(g, 0) + new.extra_storage_gb) * 1024) end;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.subscription_storage_by_plan() from public, anon, authenticated;
drop trigger if exists subscription_storage_by_plan on public.company_subscriptions;
create trigger subscription_storage_by_plan before update of plan_id, extra_storage_gb on public.company_subscriptions for each row execute function public.subscription_storage_by_plan();

-- companies already on a plan get its space now
update public.company_subscriptions s set max_file_mb = greatest(coalesce(s.max_file_mb, 0), p.storage_gb * 1024)
  from public.platform_plans p where p.id = s.plan_id and p.storage_gb is not null;

-- the owner (or system admin) sees the company's file space in settings: used and the limit, sizes only
create or replace function public.my_storage(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  return jsonb_build_object('bytes', public.company_files_bytes(p_company), 'limit_mb', (select max_file_mb from public.company_subscriptions where company_id = p_company),
    'plan_gb', (select p.storage_gb from public.company_subscriptions s join public.platform_plans p on p.id = s.plan_id where s.company_id = p_company),
    'extra_gb', (select extra_storage_gb from public.company_subscriptions where company_id = p_company));
end $$;
-- the team records the extra space the customer chose (perm subs)
create or replace function public.platform_storage_extra_set(p_company uuid, p_gb int) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('subs');
  if coalesce(p_gb, -1) < 0 or p_gb % 50 <> 0 then raise exception 'المساحة الإضافية بمضاعفات 50 جيجابايت'; end if;
  update public.company_subscriptions set extra_storage_gb = p_gb where company_id = p_company;
  if not found then raise exception 'المنشأة بلا اشتراك'; end if;
end $$;
revoke all on function public.platform_storage_extra_set(uuid, int) from public, anon;
grant execute on function public.platform_storage_extra_set(uuid, int) to authenticated;
revoke all on function public.my_storage(uuid) from public, anon;
grant execute on function public.my_storage(uuid) to authenticated;
notify pgrst, 'reload schema';
