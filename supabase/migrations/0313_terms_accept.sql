-- Re-acceptance of changed terms (2026-12-22). terms_acceptance (0049) records each user's acceptance per version; it was written
-- only at sign-up. Now every signed-in user who has not accepted the current version is asked after sign-in: the owner/admin (the
-- contracting party) accept the changes in full, any other user acknowledges a short notice. kind keeps which one, so a user who
-- only acknowledged as an employee is asked again in full after becoming an owner/admin. Per user, not per company: the read-only
-- guard (a0_ro_guard) does not apply to this table.
alter table public.terms_acceptance add column if not exists kind text not null default 'full';
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'terms_acceptance_kind_chk') then
    alter table public.terms_acceptance add constraint terms_acceptance_kind_chk check (kind in ('full', 'notice'));
  end if;
end $$;

drop policy if exists terms_own on public.terms_acceptance;
create policy terms_own on public.terms_acceptance for select using (user_id = (select auth.uid()));

-- records for the caller only; a full acceptance upgrades an earlier notice, never the other way
drop function if exists public.accept_terms(text);
create or replace function public.accept_terms(p_version text, p_full boolean default true) returns void
language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is null then raise exception 'سجّل الدخول أولاً' using errcode = '42501'; end if;
  if p_version is null or p_version !~ '^[0-9]{4}-[0-9]{2}$' then raise exception 'إصدار غير معروف'; end if;
  insert into public.terms_acceptance(user_id, version, kind)
  values ((select auth.uid()), p_version, case when coalesce(p_full, true) then 'full' else 'notice' end)
  on conflict (user_id, version) do update set kind = 'full', at = now()
    where public.terms_acceptance.kind = 'notice' and excluded.kind = 'full';
end $$;

-- the caller's acceptance of a version: 'full', 'notice' or null (not yet)
create or replace function public.terms_status(p_version text) returns text
language sql stable security definer set search_path = public as $$
  select kind from public.terms_acceptance where user_id = (select auth.uid()) and version = p_version
$$;

revoke all on function public.accept_terms(text, boolean), public.terms_status(text) from public, anon;
grant execute on function public.accept_terms(text, boolean), public.terms_status(text) to authenticated;
