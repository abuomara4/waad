-- Rasheed's unanswered questions (owner 2026-12-14: «يتعلم من الأسئلة اللي ما عرفها»): when Rasheed has no sure answer, the
-- question is kept for the company's owner and admins to see what their people ask, so Waad can add it. Kept inside Waad, per
-- company, without who asked; only the last 90 days. Waad's platform admin does not see it (company data).
create table if not exists public.assistant_misses (
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  q text not null check (length(q) between 2 and 300),
  at timestamptz not null default now()
);
create index if not exists assistant_misses_company on public.assistant_misses(company_id, at);
alter table public.assistant_misses enable row level security;
revoke all on public.assistant_misses from public, anon, authenticated;

-- any member records a question Rasheed could not answer in their own company (no name kept); old ones are dropped
create or replace function public.assistant_miss_add(p_company uuid, p_q text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(trim(coalesce(p_q, ''))) < 2 then return; end if;
  insert into public.assistant_misses(company_id, q) values (p_company, left(regexp_replace(trim(p_q), '\s+', ' ', 'g'), 300));
  delete from public.assistant_misses where company_id = p_company and at < now() - interval '90 days';
end $$;
revoke all on function public.assistant_miss_add(uuid, text) from public, anon;
grant execute on function public.assistant_miss_add(uuid, text) to authenticated;

-- the owner and admins: the questions, most asked first
create or replace function public.assistant_misses(p_company uuid) returns table(q text, n int, last_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select lower(m.q), count(*)::int, max(m.at) from public.assistant_misses m
    where m.company_id = p_company and m.at >= now() - interval '90 days' group by lower(m.q) order by count(*) desc, max(m.at) desc limit 200;
end $$;
revoke all on function public.assistant_misses(uuid) from public, anon;
grant execute on function public.assistant_misses(uuid) to authenticated;
