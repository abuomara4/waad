-- 0174 — notifications on the store apps (iPhone APNs, Android FCM), alongside Web Push (0106).
-- The phone app registers its device token after the person allows notifications (push_device_register); the notify job
-- sends the same push_due / predict_push_due events to these devices once the store keys are in its secrets
-- (APNS_KEY_P8, APNS_KEY_ID, APNS_TEAM_ID for iPhone; FCM_SERVICE_ACCOUNT for Android). Tokens are server-only.

create table if not exists public.push_devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  platform text not null check (platform in ('ios', 'android')),
  token text not null unique check (length(token) between 20 and 400 and token ~ '^[A-Za-z0-9:_.-]+$'),
  created_at timestamptz not null default now(),
  last_seen timestamptz not null default now()
);
create index if not exists push_devices_user_idx on public.push_devices(user_id);
alter table public.push_devices enable row level security;
revoke all on public.push_devices from anon, authenticated;

create or replace function public.push_device_register(p_platform text, p_token text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is null then raise exception 'سجّل الدخول أولاً' using errcode = '42501'; end if;
  if p_platform not in ('ios', 'android') then raise exception 'منصة غير معروفة'; end if;
  if (select count(*) from public.push_devices where user_id = (select auth.uid()) and token <> p_token) >= 10 then
    delete from public.push_devices where id = (select id from public.push_devices where user_id = (select auth.uid()) order by last_seen limit 1); end if;
  insert into public.push_devices(user_id, platform, token) values ((select auth.uid()), p_platform, p_token)
    on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, last_seen = now();
end $$;
create or replace function public.push_device_unregister(p_token text) returns void
language sql security definer set search_path = public as $$
  delete from public.push_devices where token = p_token and user_id = (select auth.uid())
$$;
revoke all on function public.push_device_register(text, text), public.push_device_unregister(text) from public, anon;
grant execute on function public.push_device_register(text, text), public.push_device_unregister(text) to authenticated;

-- everyone who can receive a notification: a browser (Web Push) or a store app (APNs / FCM)
create or replace view public.push_receivers with (security_invoker = true) as
  select user_id, created_at from public.push_subscriptions
  union all
  select user_id, created_at from public.push_devices;
revoke all on public.push_receivers from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.push_due()
 RETURNS TABLE(user_id uuid, key text, title text, body text, url text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
declare u record; since timestamptz;
begin
  for u in select s.user_id, min(s.created_at) as first_at from public.push_receivers s group by s.user_id loop
    since := greatest(u.first_at, now() - interval '2 days');
    perform set_config('request.jwt.claim.sub', u.user_id::text, true);
    return query
    with mine as (select m.company_id, m.employee_id from public.members m where m.user_id = u.user_id and public.member_live(m.employee_id, m.role)),
    ev as (
      select 'req:' || r.id || ':' || r.step as k, 'طلب بانتظار اعتمادك' as t,
             coalesce((select e.full_name from public.employees e where e.id = r.employee_id), '') || ' — ' || public.request_kind_ar(r.kind) as b, '#/approvals' as l
        from public.requests r join mine on mine.company_id = r.company_id
       where r.status = 'pending' and coalesce(r.step_at, r.created_at) > since and public.can_act(r, r.route[r.step + 1])
      union all
      select 'dec:' || r.id, case when r.status = 'approved' then 'اعتُمد طلبك' else 'رُفض طلبك' end, public.request_kind_ar(r.kind), '#/requests'
        from public.requests r join mine on mine.employee_id = r.employee_id
       where r.status in ('approved', 'rejected') and r.decided_at > since
      union all
      select 'sig:' || s.id, 'مستند بانتظار توقيعك', s.title, '#/sign'
        from public.signature_requests s join mine on mine.employee_id = s.employee_id
       where s.status = 'pending' and s.created_at > since
      union all
      select 'note:' || n.id, 'أشار إليك زميل في ملاحظة', left(n.body, 120), '#/home'
        from public.record_notes n join mine on mine.company_id = n.company_id
       where u.user_id = any(n.mentions) and n.created_by is distinct from u.user_id and n.created_at > since
      union all
      select 'pay:' || p.id, 'صدرت قسيمة راتبك', p.month || '/' || p.year, '#/payslips'
        from public.payroll_runs p join mine on mine.company_id = p.company_id
       where p.status <> 'draft' and p.approved_at > since and mine.employee_id is not null
         and exists(select 1 from public.payroll_lines l where l.run_id = p.id and l.employee_id = mine.employee_id)
      union all
      select 'ann:' || a.id, a.title, left(a.body, 120), '#/home'
        from public.company_announcements a join mine on mine.company_id = a.company_id
       where a.created_at > since and a.created_by is distinct from u.user_id
         and (a.department_id is null or exists(select 1 from public.employees e where e.id = mine.employee_id and e.department_id = a.department_id))
      union all
      select 'srv:' || s.id, 'استبيان جديد', s.title, '#/surveys'
        from public.surveys s join mine on mine.company_id = s.company_id
       where s.status = 'open' and s.created_at > since and s.created_by is distinct from u.user_id
      union all
      select 'fb:' || f.id, 'مطلوب رأيك في تقييم 360', coalesce((select e.full_name from public.employees e where e.id = f.employee_id), ''), '#/reviews'
        from public.review_feedback f join mine on mine.employee_id = f.rater_id
       where f.submitted_at is null and f.created_at > since
      union all
      select 'ts:' || p.id || ':' || max(t.created_at)::date, 'ساعات عمل بانتظار اعتمادك', p.name || ' — ' || count(*) || ' تسجيل', '#/mytime'
        from public.timesheets t join public.projects p on p.id = t.project_id join mine on mine.employee_id = p.manager_id
       where t.status = 'submitted' and t.employee_id <> mine.employee_id and t.created_at > since group by p.id, p.name
      union all
      select 'tsr:' || t.id, 'رُفضت ساعات عمل لك', coalesce(t.reject_note, ''), '#/mytime'
        from public.timesheets t join mine on mine.employee_id = t.employee_id
       where t.status = 'rejected' and t.reviewed_at > since
      union all
      select 'inst:' || i.id, 'قسط قرض مستحق قريبا', f.bank || ' — ' || (i.principal + i.profit) || ' — ' || i.due, '#/facilities'
        from public.facility_instalments i join public.bank_facilities f on f.id = i.facility_id join mine on mine.company_id = i.company_id
       where i.paid_on is null and f.status = 'active' and i.due <= current_date + 7 and public.has_role(i.company_id, array['owner','admin','finance'])
         and i.n = (select min(x.n) from public.facility_instalments x where x.facility_id = f.id and x.paid_on is null)
      union all
      select 'lg:' || f.id || ':' || f.expiry, 'خطاب ضمان ينتهي قريبا', f.bank || coalesce(' — ' || f.beneficiary, '') || ' — ' || f.expiry, '#/facilities'
        from public.bank_facilities f join mine on mine.company_id = f.company_id
       where f.kind = 'lg' and f.status = 'active' and f.expiry <= current_date + 30 and public.has_role(f.company_id, array['owner','admin','finance'])
      union all
      -- a request that has waited at my step longer than the company's step deadline (3 days by default); again every period
      select 'rem:' || r.id || ':' || r.step || ':' || floor(extract(epoch from now() - coalesce(r.step_at, r.created_at)) / 86400 / public.reminder_days(r.company_id))::int,
             'تذكير: طلب متأخر بانتظار اعتمادك',
             coalesce((select e.full_name from public.employees e where e.id = r.employee_id), '') || ' — ' || public.request_kind_ar(r.kind) || ' — ' || public.waited_days(r) || ' أيام', '#/approvals'
        from public.requests r join mine on mine.company_id = r.company_id
       where r.status = 'pending' and coalesce(r.step_at, r.created_at) <= now() - make_interval(days => public.reminder_days(r.company_id))
         and public.can_act(r, r.route[r.step + 1])
      union all
      select 'pw:' || r.id, 'موظف يطلب إعادة كلمة المرور', coalesce((select e.full_name from public.employees e where e.id = r.employee_id), ''), '#/employees'
        from public.staff_password_requests r join mine on mine.company_id = r.company_id
       where r.status = 'open' and r.created_at > since and public.has_role(r.company_id, array['owner','admin','hr']))
    select u.user_id, ev.k, ev.t, ev.b, ev.l from ev
     where not exists(select 1 from public.push_sent x where x.user_id = u.user_id and x.key = ev.k);
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $function$;

create or replace function public.predict_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language plpgsql security definer set search_path = public, auth as $$
declare c record; x jsonb; wk text := to_char(public.riyadh_today(), 'IYYY-IW');
begin
  perform set_config('waad.pr_sys', 'on', true);
  for c in select co.id, co.name from public.companies co where exists(select 1 from public.push_receivers ps join public.members m on m.user_id = ps.user_id where m.company_id = co.id and m.role in ('owner','admin')) loop
    for x in select * from jsonb_array_elements(public.pr_alerts_for(c.id, public.module_on(c.id, 'finance'), public.module_on(c.id, 'hr'), public.module_on(c.id, 'sales'), public.module_on(c.id, 'stock'), public.module_on(c.id, 'proj'))) loop
      return query select m.user_id, 'pr:' || (x->>'k') || ':' || c.id || ':' || wk, c.name || ' — ' || 'تنبيه تنبؤي', x->>'ar', x->>'url'
        from public.members m where m.company_id = c.id and m.role in ('owner','admin') and public.member_live(m.employee_id, m.role)
         and exists(select 1 from public.push_receivers ps where ps.user_id = m.user_id)
         and not exists(select 1 from public.push_sent s where s.user_id = m.user_id and s.key = 'pr:' || (x->>'k') || ':' || c.id || ':' || wk);
    end loop;
  end loop;
end $$;

revoke all on function public.push_due(), public.predict_push_due() from public, anon, authenticated;
notify pgrst, 'reload schema';
