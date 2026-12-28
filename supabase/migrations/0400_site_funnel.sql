-- Waad ERP — 0400 the website's counter: every page, and how far the request form is taken.
-- The counter (0062) knew four pages only, so prices, large companies, the calculators and the request form were never counted.
--   * site_hit: the pages of the website as they are now, and the seven languages.
--   * site_funnel: per day, how many opened the request form, began to fill it and sent it, and from which page they came.
--   * platform_site_funnel(days): the admin site reads it. Daily totals only, as in 0062: no cookie, no address, no visitor id, and
--     nothing that ties a request to a count.

create or replace function public.site_page_ok(p text) returns text language sql immutable set search_path = public as $$
  select case when p in ('home','modules','trust','contact','pricing','enterprise','security','knowledge','industries','industry','tools','status','request','procurement',
    'partners','one-system','guide','founding','disclosure','customers','accountants','about','updates') then p end $$;
revoke all on function public.site_page_ok(text) from public, anon, authenticated;

alter table public.site_stats drop constraint if exists site_stats_page_check;
alter table public.site_stats add constraint site_stats_page_check check (length(page) <= 20 and page ~ '^[a-z-]+$');
alter table public.site_stats drop constraint if exists site_stats_lang_check;
alter table public.site_stats add constraint site_stats_lang_check check (lang in ('ar','en','ur','hi','tl','bn','zh'));

create or replace function public.site_hit(p_page text, p_source text, p_device text, p_lang text, p_kind text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_page text := public.site_page_ok(p_page);
  v_src text := case when p_source in ('direct','whatsapp','google','bing','x','linkedin','instagram','snapchat','tiktok','facebook') then p_source else 'other' end;
  v_dev text := case when p_device in ('mobile','tablet','desktop') then p_device else 'desktop' end;
  v_lang text := case when p_lang in ('en','ur','hi','tl','bn','zh') then p_lang else 'ar' end;
begin
  if v_page is null or coalesce(p_kind, '') not in ('view','visit','cta') then return; end if;
  insert into public.site_stats as s(day, page, source, device, lang, views, visits, cta)
  values (public.riyadh_today(), v_page, v_src, v_dev, v_lang, (p_kind <> 'cta')::int, (p_kind = 'visit')::int, (p_kind = 'cta')::int)
  on conflict (day, page, source, device, lang) do update
    set views = s.views + excluded.views, visits = s.visits + excluded.visits, cta = s.cta + excluded.cta;
end $$;
revoke all on function public.site_hit(text, text, text, text, text) from public;
grant execute on function public.site_hit(text, text, text, text, text) to anon, authenticated;

create table if not exists public.site_funnel (
  day date not null,
  page text not null check (length(page) <= 20 and page ~ '^[a-z-]+$'),   -- the page they came from; «other» = straight to the form or from outside
  source text not null check (source in ('direct','whatsapp','google','bing','x','linkedin','instagram','snapchat','tiktok','facebook','other')),
  opened int not null default 0,
  started int not null default 0,
  sent int not null default 0,
  primary key (day, page, source));
alter table public.site_funnel enable row level security;   -- no policy: read and written through the functions below only
revoke all on public.site_funnel from public, anon, authenticated;
drop trigger if exists a0_view_guard on public.site_funnel;
create trigger a0_view_guard before insert or update or delete on public.site_funnel for each row when (coalesce(current_setting('waad.vw', true), '') <> '') execute function public.view_guard('-');

create or replace function public.site_funnel_hit(p_step text, p_page text, p_source text) returns void
language plpgsql security definer set search_path = public as $$
declare v_page text := coalesce(public.site_page_ok(p_page), 'other');
  v_src text := case when p_source in ('direct','whatsapp','google','bing','x','linkedin','instagram','snapchat','tiktok','facebook') then p_source else 'other' end;
begin
  if coalesce(p_step, '') not in ('opened','started','sent') then return; end if;
  if v_page = 'request' then v_page := 'other'; end if;
  insert into public.site_funnel as s(day, page, source, opened, started, sent)
  values (public.riyadh_today(), v_page, v_src, (p_step = 'opened')::int, (p_step = 'started')::int, (p_step = 'sent')::int)
  on conflict (day, page, source) do update set opened = s.opened + excluded.opened, started = s.started + excluded.started, sent = s.sent + excluded.sent;
end $$;
revoke all on function public.site_funnel_hit(text, text, text) from public;
grant execute on function public.site_funnel_hit(text, text, text) to anon, authenticated;

create or replace function public.platform_site_funnel(p_days int default 30)
returns table(day date, page text, source text, opened int, started int, sent int)
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_platform_admin(), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select s.day, s.page, s.source, s.opened, s.started, s.sent from public.site_funnel s
    where s.day > public.riyadh_today() - least(greatest(coalesce(p_days, 30), 1), 366) order by s.day desc;
end $$;
revoke all on function public.platform_site_funnel(int) from public, anon;
grant execute on function public.platform_site_funnel(int) to authenticated;
