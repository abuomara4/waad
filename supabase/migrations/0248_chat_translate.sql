-- 0248 — conversations in the reader's language (owner's decision 2026-12-12: «يرسل بالعربي ويروح له بلغته والعكس», fast,
-- unnoticed, on every device, every worker language). Team chat, confidential reports, notes on records, service and IT tickets
-- and website visitor chat (read by the company). The Edge Function «translate» reads the messages WITH THE READER'S OWN LOGIN (so only
-- what they may already see), sends only the message text to Microsoft Translator, and keeps the result in msg_tr (server-only), so
-- each message is translated once per language. The owner or admin can turn it off for the company (chat_translate_set); then no
-- message text leaves Waad. The exception to «no company data to outside services» is written in the privacy policy (legal.js).

alter table public.companies add column if not exists chat_translate boolean not null default true;

create table if not exists public.msg_tr (
  src text not null check (src in ('chat', 'grievance', 'note', 'ticket', 'it', 'visitor')),
  ref text not null check (length(ref) between 1 and 40),
  lang text not null check (lang in ('ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh')),
  body text not null check (length(body) <= 8000),
  same boolean not null default false,   -- the message was already in this language: shown as written
  at timestamptz not null default now(),
  primary key (src, ref, lang)
);
alter table public.msg_tr enable row level security;
revoke all on public.msg_tr from public, anon, authenticated;   -- read and written only by the server function (service key)

create or replace function public.chat_translate_set(p_company uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  update public.companies set chat_translate = coalesce(p_on, false) where id = p_company;
end $$;
revoke all on function public.chat_translate_set(uuid, boolean) from public, anon;
grant execute on function public.chat_translate_set(uuid, boolean) to authenticated;

-- confidential reports have no table access from the app (0154): the messages the caller may see — the reporter or the
-- handler of that report — for the translate function, which calls this with the caller's own login
create or replace function public.grievance_msg_texts(p_ids uuid[]) returns table(id uuid, body text, company_id uuid)
language sql stable security definer set search_path = public as $$
  select m.id, m.body, m.company_id from public.grievance_messages m join public.grievances g on g.id = m.grievance_id
   where m.id = any(coalesce(p_ids, '{}'::uuid[])) and cardinality(p_ids) <= 50
     and (g.employee_id = public.my_employee(g.company_id) or coalesce(public.grievance_handler(g.company_id, g.to_whom), false))
  union all   -- the report's own text (its first message)
  select g.id, g.body, g.company_id from public.grievances g
   where g.id = any(coalesce(p_ids, '{}'::uuid[])) and cardinality(p_ids) <= 50
     and (g.employee_id = public.my_employee(g.company_id) or coalesce(public.grievance_handler(g.company_id, g.to_whom), false))
$$;
revoke all on function public.grievance_msg_texts(uuid[]) from public, anon;
grant execute on function public.grievance_msg_texts(uuid[]) to authenticated;

-- the same report lists as 0154, now with each message's id (so the screen can show it translated)
create or replace function public.grievance_mine(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'no', g.no, 'category', g.category, 'subject', g.subject, 'body', g.body, 'anonymous', g.anonymous, 'to', g.to_whom,
      'status', g.status, 'resolution', g.resolution, 'created_at', g.created_at,
      'messages', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'side', m.side, 'body', m.body, 'at', m.created_at) order by m.created_at) from public.grievance_messages m where m.grievance_id = g.id), '[]'))
      order by g.created_at desc) from public.grievances g where g.employee_id = me), '[]');
end $$;
create or replace function public.grievance_inbox(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','hr']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'no', g.no, 'category', g.category, 'subject', g.subject, 'body', g.body, 'anonymous', g.anonymous, 'to', g.to_whom,
      'status', g.status, 'resolution', g.resolution, 'created_at', g.created_at, 'updated_at', g.updated_at,
      'reporter', case when g.anonymous then null else (select jsonb_build_object('name', e.full_name, 'no', e.emp_no, 'job', e.job_title) from public.employees e where e.id = g.employee_id) end,
      'messages', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'side', m.side, 'body', m.body, 'at', m.created_at) order by m.created_at) from public.grievance_messages m where m.grievance_id = g.id), '[]'))
      order by (g.status in ('open','review')) desc, g.created_at desc)
    from public.grievances g where g.company_id = p_company and public.grievance_handler(p_company, g.to_whom)), '[]');
end $$;
