-- 0209 — reference companies (owner's go-ahead 2026-12-06, after the buyer panel: «no company my size I can call»).
-- The owner of a company chooses, from settings, what Waad may say about it: a phone call with a prospect, a written story,
-- the company's name or logo on the website. The Waad team sees the companies that agreed, with counts only (staff, payroll
-- runs, months on Waad), never their records. Nothing is published without the owner's yes, and he can withdraw at any time.
alter table public.companies add column if not exists ref_call boolean not null default false,
  add column if not exists ref_story boolean not null default false,
  add column if not exists ref_logo boolean not null default false,
  add column if not exists ref_contact text check (ref_contact is null or length(ref_contact) <= 120),
  add column if not exists ref_at timestamptz;

create or replace function public.reference_set(p_company uuid, p_call boolean, p_story boolean, p_logo boolean, p_contact text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner']) then raise exception 'لمالك المنشأة فقط' using errcode = '42501'; end if;
  if coalesce(p_call, false) and length(btrim(coalesce(p_contact, ''))) < 3 then raise exception 'اكتب من يرد على الاتصال ورقمه'; end if;
  update public.companies set ref_call = coalesce(p_call, false), ref_story = coalesce(p_story, false), ref_logo = coalesce(p_logo, false),
    ref_contact = case when coalesce(p_call, false) then left(btrim(p_contact), 120) end,
    ref_at = case when coalesce(p_call, false) or coalesce(p_story, false) or coalesce(p_logo, false) then coalesce(ref_at, now()) end
   where id = p_company;
end $$;

-- the Waad team: the companies that agreed, with counts only
create or replace function public.platform_references() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'size', c.size_band, 'industry', c.industry, 'city', c.city,
      'call', c.ref_call, 'story', c.ref_story, 'logo', c.ref_logo, 'contact', c.ref_contact, 'since', c.ref_at::date,
      'status', s.status, 'plan', (select p.name from public.platform_plans p where p.id = s.plan_id),
      'months', greatest(0, (extract(year from age(public.riyadh_today(), c.created_at::date)) * 12 + extract(month from age(public.riyadh_today(), c.created_at::date))))::int,
      'employees', (select count(*) from public.employees e where e.company_id = c.id and (e.end_date is null or e.end_date >= public.riyadh_today())),
      'payrolls', (select count(*) from public.payroll_runs r where r.company_id = c.id and r.status in ('approved', 'paid')))
    order by c.ref_at)
    from public.companies c left join public.company_subscriptions s on s.company_id = c.id
   where c.ref_call or c.ref_story or c.ref_logo), '[]');
end $$;
revoke all on function public.reference_set(uuid, boolean, boolean, boolean, text), public.platform_references() from public, anon;
grant execute on function public.reference_set(uuid, boolean, boolean, boolean, text), public.platform_references() to authenticated;
notify pgrst, 'reload schema';
