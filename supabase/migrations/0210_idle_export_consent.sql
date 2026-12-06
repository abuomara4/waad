-- 0210 — two gaps from the procurement pack's self-assessment against NCA CCC-2:2024 (owner's go-ahead 2026-12-06):
-- * 2-2-P-1-2 (session timeout): the owner or system admin sets an idle limit; a device with no use for that many minutes
--   signs out (client side, every user of the company). Off by default.
-- * 2-2-P-1-9 (the tenant's approval before the provider touches its data): the Waad team can no longer export a company's
--   data on its own word. It asks; the company owner approves or refuses inside Waad; an approval allows ONE export within
--   48 hours. Every step is kept (never deleted), and the owner is e-mailed when a request arrives (notify job).

alter table public.companies add column if not exists idle_minutes int check (idle_minutes is null or idle_minutes between 5 and 480);

create or replace function public.idle_policy_set(p_company uuid, p_minutes int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if p_minutes is not null and (p_minutes < 5 or p_minutes > 480) then raise exception 'اختر مدة بين 5 دقائق و8 ساعات'; end if;
  update public.companies set idle_minutes = p_minutes where id = p_company;
end $$;

create table if not exists public.export_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  reason text not null check (length(reason) between 5 and 300),
  requested_by uuid,
  requested_email text,
  requested_at timestamptz not null default now(),
  status text not null default 'pending' check (status in ('pending','approved','refused','used','withdrawn')),
  decided_by uuid,
  decided_name text,
  decided_at timestamptz,
  used_at timestamptz,
  notified_at timestamptz          -- the owner was e-mailed about the request (notify job)
);
create index if not exists export_requests_company_idx on public.export_requests(company_id, requested_at desc);
alter table public.export_requests enable row level security;
-- the company owner reads the company's requests; nobody writes except through the functions below
drop policy if exists export_requests_owner_read on public.export_requests;
create policy export_requests_owner_read on public.export_requests for select using (public.has_role(company_id, array['owner']));
revoke all on public.export_requests from anon;
revoke insert, update, delete on public.export_requests from authenticated;
grant select on public.export_requests to authenticated;

-- the record of who asked and who decided never changes, and nothing is deleted (except inside platform_company_purge, 0101)
create or replace function public.export_requests_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if not public.purging() then raise exception 'طلبات التصدير لا تُحذف' using errcode = '42501'; end if;
    return old; end if;
  if (new.company_id, new.reason, new.requested_by, new.requested_email, new.requested_at) is distinct from (old.company_id, old.reason, old.requested_by, old.requested_email, old.requested_at)
     or (old.status in ('refused','used','withdrawn') and new.status is distinct from old.status) then
    raise exception 'طلب التصدير لا يتغيّر بعد البت فيه' using errcode = '42501'; end if;
  return new;
end $$;
drop trigger if exists export_requests_guard on public.export_requests;
create trigger export_requests_guard before update or delete on public.export_requests for each row execute function public.export_requests_guard();

-- an approval is good for one export within 48 hours
create or replace function public.export_request_live(p_company uuid) returns public.export_requests
language sql stable security definer set search_path = public as $$
  select * from public.export_requests where company_id = p_company and status = 'approved' and decided_at > now() - interval '48 hours'
   order by decided_at desc limit 1
$$;

-- the Waad team asks (only those allowed to export)
create or replace function public.platform_export_request(p_company uuid, p_reason text) returns uuid
language plpgsql security definer set search_path = public, auth as $$
declare v uuid;
begin
  perform public.platform_need('export');
  perform public.platform_guard();
  if not exists(select 1 from public.companies where id = p_company) then raise exception 'المنشأة غير موجودة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب التصدير كما سيقرؤه المالك'; end if;
  if exists(select 1 from public.export_requests where company_id = p_company and status = 'pending') then raise exception 'يوجد طلب بانتظار رد المالك'; end if;
  insert into public.export_requests(company_id, reason, requested_by, requested_email)
  values (p_company, left(btrim(p_reason), 300), auth.uid(), (select email from auth.users where id = auth.uid())) returning id into v;
  return v;
end $$;

-- the Waad team sees where a company's requests stand (no company data)
create or replace function public.platform_export_requests(p_company uuid) returns setof public.export_requests
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return query select * from public.export_requests where company_id = p_company order by requested_at desc limit 20;
end $$;

-- the Waad team withdraws its own pending request
create or replace function public.platform_export_withdraw(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('export');
  perform public.platform_guard();
  update public.export_requests set status = 'withdrawn', decided_at = now() where id = p_id and status = 'pending';
  if not found then raise exception 'لا يوجد طلب بانتظار الرد'; end if;
end $$;

-- the company owner decides
create or replace function public.export_request_decide(p_id uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$
declare r public.export_requests;
begin
  select * into r from public.export_requests where id = p_id for update;
  if r.id is null or not public.has_role(r.company_id, array['owner']) then raise exception 'لمالك المنشأة فقط' using errcode = '42501'; end if;
  if r.status <> 'pending' then raise exception 'بُتّ في هذا الطلب من قبل'; end if;
  update public.export_requests set status = case when coalesce(p_ok, false) then 'approved' else 'refused' end,
         decided_by = auth.uid(), decided_name = public.signer_name(r.company_id), decided_at = now() where id = p_id;
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data)
  values (r.company_id, auth.uid(), case when coalesce(p_ok, false) then 'approve' else 'reject' end, 'export_request', p_id::text, jsonb_build_object('reason', r.reason));
end $$;

-- the platform export now needs the owner's live approval, and uses it up
create or replace function public.platform_company_export(p_company uuid, p_reason text, p_files boolean default false) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare c public.companies; d jsonb; a public.export_requests;
begin
  perform public.platform_need('export');
  perform public.platform_guard();
  select * into c from public.companies where id = p_company;
  if c.id is null then raise exception 'المنشأة غير موجودة'; end if;
  a := public.export_request_live(p_company);
  if a.id is null then raise exception 'لا توجد موافقة سارية من مالك المنشأة: اطلبها أولا، وتصلح لتصدير واحد خلال 48 ساعة'; end if;
  if (select count(*) from public.company_exports_log where by_user = auth.uid() and at > now() - interval '1 hour') >= 5 then
    raise exception 'حاولت التصدير كثيراً — انتظر ساعة ثم أعد المحاولة'; end if;
  update public.export_requests set status = 'used', used_at = now() where id = a.id;
  insert into public.company_exports_log(company_ref, company_name, by_user, by_email, reason, with_files)
  values (c.id, c.name, auth.uid(), (select email from auth.users where id = auth.uid()),
          a.reason || ' · ' || coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'وافق المالك') || ' (' || coalesce(a.decided_name, '') || ')', coalesce(p_files, false));
  d := public.company_export_data(p_company, coalesce(p_files, false));
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data)
  values (p_company, auth.uid(), 'export', 'company', p_company::text, jsonb_build_object('files', p_files, 'by', 'waad', 'reason', a.reason, 'approval', a.id, 'tables', d->'n_tables', 'rows', d->'n_rows'));
  perform public.access_add(p_company, auth.uid(), 'فريق وعد', 'export', null, p_company::text, left(a.reason, 150));
  return (d - 'n_tables' - 'n_rows') || jsonb_build_object('company_name', c.name, 'company_code', c.code);
end $$;

revoke all on function public.export_requests_guard(), public.export_request_live(uuid) from public, anon, authenticated;
revoke all on function public.idle_policy_set(uuid, int), public.platform_export_request(uuid, text), public.platform_export_requests(uuid),
  public.platform_export_withdraw(uuid), public.export_request_decide(uuid, boolean), public.platform_company_export(uuid, text, boolean) from public, anon;
grant execute on function public.idle_policy_set(uuid, int), public.platform_export_request(uuid, text), public.platform_export_requests(uuid),
  public.platform_export_withdraw(uuid), public.export_request_decide(uuid, boolean), public.platform_company_export(uuid, text, boolean) to authenticated;
notify pgrst, 'reload schema';
