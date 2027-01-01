-- 0420: any of Waad's papers leaves by e-mail or by WhatsApp, as the one who sends it chooses (the owner, 2 January 2027): with its subject,
-- its text and the name of its file. What is sent is a copy the server makes of the paper itself, not what the browser says it is.
create table if not exists public.platform_paper_mails (
  id uuid primary key default gen_random_uuid(), kind text not null check (kind in ('quote', 'doc', 'invoice', 'credit')), ref text not null, lang text not null check (lang in ('ar', 'en', 'both')),
  to_email text not null check (to_email ~* '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' and length(to_email) <= 200), subject text not null check (length(subject) between 1 and 200), body text not null check (length(body) between 1 and 4000), file_name text not null check (length(file_name) between 5 and 180),
  sheet jsonb not null, status text not null default 'queued' check (status in ('queued', 'sent', 'failed')), tries int not null default 0, sent_at timestamptz, created_by uuid default auth.uid(), created_at timestamptz not null default now());
alter table public.platform_paper_mails enable row level security;
revoke all on public.platform_paper_mails from anon, authenticated;
create index if not exists platform_paper_mails_ref on public.platform_paper_mails(kind, ref); create index if not exists platform_paper_mails_due on public.platform_paper_mails(created_at) where status = 'queued';
drop trigger if exists a0_view_guard on public.platform_paper_mails; create trigger a0_view_guard before insert or update or delete on public.platform_paper_mails for each row execute function public.view_guard();
drop trigger if exists z9_platform_act on public.platform_paper_mails; create trigger z9_platform_act after insert or update or delete on public.platform_paper_mails for each row execute function public.platform_act();
alter table public.platform_quotes drop constraint if exists platform_quotes_status_check;
alter table public.platform_quotes add constraint platform_quotes_status_check check (status in ('queued', 'sent', 'failed', 'shared', 'ready'));   -- ready: saved, not given to anybody yet

create or replace function public.paper_need(p_kind text) returns void language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  if p_kind = 'quote' then perform public.platform_quote_need(); else perform public.platform_need('billing'); end if;
end $$;
revoke all on function public.paper_need(text) from public, anon, authenticated;
create or replace function public.platform_paper_send(p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare k text := p->>'kind'; r text := p->>'ref'; em text := lower(btrim(coalesce(p->>'email', ''))); l text := coalesce(p->>'lang', 'ar'); sj text := btrim(regexp_replace(coalesce(p->>'subject', ''), '[\r\n]+', ' ', 'g')); bd text := btrim(coalesce(p->>'body', ''));
  fn text := btrim(regexp_replace(coalesce(p->>'file', ''), '[\\/:*?"<>|[:cntrl:]]+', ' ', 'g')); s jsonb; v uuid;
begin
  if k is null or k not in ('quote', 'doc', 'invoice', 'credit') then raise exception 'اختر نوع المستند'; end if;
  perform public.paper_need(k);
  if em !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' then raise exception 'اكتب بريدا صحيحا للعميل'; end if;
  if l not in ('ar', 'en', 'both') or (k in ('invoice', 'credit') and l = 'en') then raise exception 'الفاتورة تصدر بالعربية، ومعها الإنجليزية إن أردت'; end if;
  if sj = '' then raise exception 'اكتب عنوان الرسالة'; end if;
  if bd = '' then raise exception 'اكتب نص الرسالة'; end if;
  if length(sj) > 200 or length(bd) > 4000 then raise exception 'نص الرسالة طويل'; end if;
  fn := btrim(regexp_replace(regexp_replace(fn, '(\.pdf)+\s*$', '', 'i'), '\s+', ' ', 'g')); if fn = '' then raise exception 'اكتب اسم الملف'; end if; fn := left(fn, 170) || '.pdf';
  if k = 'quote' then s := public.platform_quote_doc(r); l := s->>'lang'; if (s->>'expires_on')::date < public.riyadh_today() then raise exception 'انتهت مدة هذا العرض: أنشئ عرضا جديدا'; end if;
  elsif k = 'doc' then s := public.platform_doc_get(r); if s->>'void' is not null then raise exception 'المستند ملغى'; end if;
  elsif k = 'invoice' then s := public.waad_invoice(r::uuid);
  else s := public.waad_credit_note(r::uuid) || '{"credit": true}'; end if;
  if s is null then raise exception 'المستند غير موجود'; end if;
  if (select count(*) from public.platform_paper_mails where to_email = em and created_at > now() - interval '1 day') >= 10 then raise exception 'أُرسلت عشرة مستندات لهذا البريد اليوم'; end if;
  insert into public.platform_paper_mails(kind, ref, lang, to_email, subject, body, file_name, sheet) values (k, r, l, em, sj, bd, fn, s) returning id into v;
  return v;
end $$;
-- to whom this paper went, and whether it left
create or replace function public.platform_paper_log(p_kind text, p_ref text) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.paper_need(p_kind);
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'email', m.to_email, 'status', m.status, 'at', coalesce(m.sent_at, m.created_at), 'by', (select a.username from public.platform_admins a where a.user_id = m.created_by)) order by m.created_at desc)
    from public.platform_paper_mails m where m.kind = p_kind and m.ref = p_ref), '[]'::jsonb);
end $$;
create or replace function public.platform_paper_retry(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare k text;
begin
  select kind into k from public.platform_paper_mails where id = p_id; perform public.paper_need(coalesce(k, 'doc'));
  update public.platform_paper_mails set status = 'queued', tries = 0 where id = p_id and status = 'failed';
  if not found then raise exception 'الرسالة غير موجودة أو في طريقها'; end if;
end $$;
-- a quotation handed over by WhatsApp or as a file: said when it is done, not when it is written
create or replace function public.platform_quote_handed(p_no text) returns void language plpgsql security definer set search_path = public as $$
declare q public.platform_quotes;
begin
  perform public.platform_quote_need();
  update public.platform_quotes set status = 'shared', sent_at = now() where no = p_no and status = 'ready' returning * into q;
  if q.id is null then return; end if;
  update public.site_requests set status = 'quoted', quote_amount = q.total, quote_on = public.riyadh_today() where id = q.request_id and status not in ('won', 'lost');
end $$;
-- for the mail job only
create or replace function public.paper_mails_due() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'kind', m.kind, 'lang', m.lang, 'to_email', m.to_email, 'subject', m.subject, 'body', m.body, 'file_name', m.file_name, 'sheet', m.sheet) order by m.created_at), '[]'::jsonb)
    from (select * from public.platform_paper_mails where status = 'queued' order by created_at limit 20) m
$$;
create or replace function public.paper_mail_done(p_id uuid, p_ok boolean) returns void language plpgsql security definer set search_path = public as $$
declare m public.platform_paper_mails; q public.platform_quotes;
begin
  select * into m from public.platform_paper_mails where id = p_id and status = 'queued' for update;
  if m.id is null then return; end if;
  if not coalesce(p_ok, false) then update public.platform_paper_mails set tries = tries + 1, status = case when tries >= 2 then 'failed' else 'queued' end where id = p_id; return; end if;
  update public.platform_paper_mails set status = 'sent', sent_at = now(), tries = tries + 1 where id = p_id;
  if m.kind <> 'quote' then return; end if;
  update public.platform_quotes set status = 'sent', sent_at = now() where no = m.ref returning * into q;
  update public.site_requests set status = 'quoted', quote_amount = q.total, quote_on = public.riyadh_today() where id = q.request_id and status not in ('won', 'lost');
end $$;
do $$ declare f regprocedure; x text[]; d text; begin
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname in ('platform_paper_send', 'platform_paper_log', 'platform_paper_retry', 'platform_quote_handed') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  revoke all on function public.paper_mails_due(), public.paper_mail_done(uuid, boolean) from public, anon, authenticated;
  foreach x slice 1 in array array[
    ['public.platform_act()', '|sub_before|inv_data|sign|', '|sub_before|inv_data|sheet|sign|'],
    ['public.platform_quote_send(jsonb)', 'share boolean := coalesce(p->>''via'', ''mail'') = ''share'';', 'share boolean := coalesce(p->>''via'', ''mail'') in (''share'', ''ready'');'],
    ['public.platform_quote_send(jsonb)', 'case when share then ''shared'' else ''queued'' end, case when share then now() end', 'case when p->>''via'' = ''ready'' then ''ready'' when share then ''shared'' else ''queued'' end, case when p->>''via'' = ''share'' then now() end'],
    ['public.platform_quote_send(jsonb)', 'if share then update public.site_requests', 'if p->>''via'' = ''share'' then update public.site_requests'],
    -- the kick of the mail job (0339) sees them too
    ['public.job_work_due()', 'if exists(select 1 from public.reports_due() limit 1) then return true; end if;', 'if exists(select 1 from public.platform_paper_mails where status = ''queued'') or exists(select 1 from public.platform_quotes where status = ''queued'') then return true; end if; if exists(select 1 from public.reports_due() limit 1) then return true; end if;']] loop
    d := pg_get_functiondef(x[1]::regprocedure);
    if position(x[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, x[2], ''))) / length(x[2]) <> 1 then raise exception '0420: % is not as expected: %', x[1], left(x[2], 50); end if;
    execute replace(d, x[2], x[3]);
  end loop; end $$;
notify pgrst, 'reload schema';
