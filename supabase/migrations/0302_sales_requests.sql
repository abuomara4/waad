-- Waad ERP — 0302 sales requests inside the system.
-- Changing the plan or opening a section is a sale (the owner signs paper contracts, 0300), so it reaches the Waad team as a
-- support request of a new kind 'sales' («طلب مبيعات أو اشتراك»), never as a trip to the marketing website.
--   * support_tickets.kind gains 'sales'; only the company's owner or admin may send one (support_open).
--   * the admin site lists open sales requests first (platform_tickets), shows a badge, a filter and a count on its home.
--   * the notify job e-mails the team once per sales request (sales_alerts_due / sales_alert_sent, server only; WhatsApp: the count only).

alter table public.support_tickets drop constraint if exists support_tickets_kind_check;
alter table public.support_tickets add constraint support_tickets_kind_check check (kind in ('question','problem','suggestion','sales'));

create or replace function public.support_open(p_company uuid, p_kind text, p_subject text, p_body text, p_route text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; k text := coalesce(nullif(p_kind, ''), 'question');
begin
  if not coalesce(public.support_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k not in ('question','problem','suggestion','sales') then raise exception 'نوع طلب غير معروف'; end if;
  -- a plan change or a new section binds the company: its owner or admin asks for it
  if k = 'sales' and not coalesce(public.has_role(p_company, array['owner','admin']), false) then
    raise exception 'طلب المبيعات لمالك المنشأة أو مديرها' using errcode = '42501';
  end if;
  if (select count(*) from public.support_tickets where company_id = p_company and created_at > now() - interval '1 day') >= 10 then
    raise exception 'وصلت حد ١٠ طلبات في اليوم — تواصل معنا بالواتساب إذا الأمر عاجل';
  end if;
  insert into public.support_tickets(company_id, kind, subject, body, route)
  values (p_company, k, trim(p_subject), trim(p_body), left(regexp_replace(coalesce(p_route, ''), '[0-9a-f]{8}-[0-9a-f-]{27}', ':id', 'g'), 120))
  returning id into v;
  return v;
end $$;
revoke all on function public.support_open(uuid, text, text, text, text) from public, anon;
grant execute on function public.support_open(uuid, text, text, text, text) to authenticated;

-- the admin site: the same columns as before (0072); open sales requests come first
create or replace function public.platform_tickets(p_status text default null)
returns table(id uuid, company_id uuid, company text, owner_email text, author text, kind text, subject text, body text, route text,
              status text, reply text, replied_at timestamptz, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return query select t.id, t.company_id, c.name,
      (select u.email::text from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id and m.role = 'owner' limit 1),
      (select u.email::text from auth.users u where u.id = t.user_id), t.kind, t.subject, t.body, t.route, t.status, t.reply, t.replied_at, t.created_at
    from public.support_tickets t join public.companies c on c.id = t.company_id
   where p_status is null or t.status = p_status
   order by (t.status = 'open') desc, (t.status = 'open' and t.kind = 'sales') desc, t.created_at desc limit 300;
end $$;
revoke all on function public.platform_tickets(text) from public, anon;
grant execute on function public.platform_tickets(text) to authenticated;

/* ---------- the notify job (server only): each new sales request, once ---------- */
create or replace function public.sales_alerts_due() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', c.name, 'subject', t.subject, 'body', left(t.body, 600),
           'author', (select u.email::text from auth.users u where u.id = t.user_id), 'created_at', t.created_at) order by t.created_at), '[]')
    from public.support_tickets t join public.companies c on c.id = t.company_id
   where t.kind = 'sales' and t.notified_at is null
$$;
create or replace function public.sales_alert_sent(p_id uuid) returns void
language sql security definer set search_path = public as $$
  update public.support_tickets set notified_at = now() where id = p_id and kind = 'sales' and notified_at is null
$$;
revoke all on function public.sales_alerts_due(), public.sales_alert_sent(uuid) from public, anon, authenticated;
