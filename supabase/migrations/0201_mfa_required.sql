-- 0201 — the owner can require two-step verification for the company's management (owner's go-ahead 2026-12-04, from the
-- comparison with the big systems). Since 0049 an account with an authenticator needs the code (aal2) for every role check; now,
-- when a company sets mfa_required, an account that holds any role other than «employee» there and has no authenticator also fails
-- aal_ok() — everywhere, so it sees nothing until it adds one (the app opens the setup screen first; adding an authenticator is a
-- sign-in service call, not a database read). Employees with only the «employee» role are not affected.
alter table public.companies add column if not exists mfa_required boolean not null default false;

-- does a company I manage require two-step verification? (no aal_ok inside: it must answer before the account has a code)
create or replace function public.mfa_required_me() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.members m join public.companies c on c.id = m.company_id
                 where m.user_id = (select auth.uid()) and c.mfa_required and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0))
$$;
create or replace function public.aal_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(auth.jwt()->>'aal', 'aal1') = 'aal2'
      or (not exists(select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') and not public.mfa_required_me())
$$;
create or replace function public.mfa_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('enrolled', exists(select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified'),
                            'aal', coalesce(auth.jwt()->>'aal', 'aal1'), 'required', public.mfa_required_me())
$$;
-- the owner or the system admin switches it; switching it on needs the caller's own verified session first, so nobody locks
-- themselves out by mistake
create or replace function public.mfa_policy_set(p_company uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if p_on and coalesce(auth.jwt()->>'aal', 'aal1') <> 'aal2' then raise exception 'فعّل التحقق بخطوتين لحسابك أولا، ثم ادخل به، ثم اجعله إلزاميا'; end if;
  update public.companies set mfa_required = coalesce(p_on, false) where id = p_company;
end $$;
-- who in the company has an authenticator (owner/admin; for the users page)
create or replace function public.members_mfa(p_company uuid) returns table(user_id uuid, mfa boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  return query select m.user_id, exists(select 1 from auth.mfa_factors f where f.user_id = m.user_id and f.status = 'verified')
    from public.members m where m.company_id = p_company and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0);
end $$;
revoke all on function public.mfa_required_me(), public.mfa_policy_set(uuid, boolean), public.members_mfa(uuid) from public, anon;
grant execute on function public.mfa_required_me(), public.mfa_policy_set(uuid, boolean), public.members_mfa(uuid) to authenticated;
notify pgrst, 'reload schema';
