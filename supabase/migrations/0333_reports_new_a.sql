-- 0333 — reports and dashboards from the «غير موجودة» list, part A (owner 2026-12-23):
--  1. Outside recipients of the periodic reports (board, partners, auditor, investor, bank) who have no Waad account: report_outsiders,
--     the owner picks each one's reports, sections, branch and department; due by report_outsiders_due (the notify job).
--  2. A protected report: a company sends its members a link to the kept copy (sign-in) instead of the PDF (companies.report_delivery);
--     an outsider gets a private link (64 hex characters, expires, revocable, views counted) or the PDF locked with a password the owner
--     sets (report_outsider_keys: never readable by a signed-in user, only by the job; never audited, the audit log would hold it).
--  3. A copy of every report sent, as it was sent, for every recipient (report_copies, report_copy_make / report_copy_done by the job;
--     report_copies_list / report_copy_get in Waad; report_link_view for the outsider's link). A daily report's copy keeps only the
--     recipient's sections (report_day_pick).
--  4. The fully loaded cost of each employee (emp_cost_report): payroll and the employer's GOSI share, the end-of-service accrual on the
--     full Art. 84 award at the current wage (half a month a year for the first five years, a month a year after; site/kb/articles.py),
--     medical insurance premiums (yearly premium spread by day), iqama / work-permit and other government fees (spread over their period),
--     issued travel tickets. Fines are left out (a penalty, not a cost of employing).
--  5. Company targets against the dashboards' own figures (kpi_lib extended): measures `d_*` computed by dash_metric for the current
--     month / quarter / fiscal year, per branch or department, linked to an OKR key result whose «current» follows the figure on refresh;
--     kpi_board shows each member only the figures his dashboards show him (dash_metric's rules), plus gross margin (as sales_margin 0310)
--     and the wage-protection on-time rate (wps_index 0319).

/* ============================ 1. outside recipients ============================ */
create table if not exists public.report_outsiders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 150),
  title text check (title is null or length(title) <= 150),
  email text not null check (length(email) <= 200 and email ~* '^[^@\s]+@[^@\s]+\.[a-z]{2,}$'),
  org text not null default 'other' check (org in ('board','partner','auditor','investor','bank','other')),
  sections text[] not null default '{exec}' check (cardinality(sections) between 1 and 8 and sections <@ array['exec','hr','fin','sales','purch','stock','proj','forecast']),
  kinds text[] not null default '{month}' check (cardinality(kinds) between 1 and 5 and kinds <@ array['week','month','quarter','half','year']),
  branch_id uuid references public.branches(id) on delete set null,
  dept_id uuid references public.departments(id) on delete set null,
  delivery text not null default 'link' check (delivery in ('link','pdf_pw')),
  link_days int not null default 30 check (link_days between 1 and 90),
  active boolean not null default true,
  sent jsonb not null default '{}',
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists report_outsiders_co on public.report_outsiders(company_id);
alter table public.report_outsiders enable row level security;
revoke all on public.report_outsiders from public, anon, authenticated;
grant select on public.report_outsiders to authenticated;
drop policy if exists rout_read on public.report_outsiders;
create policy rout_read on public.report_outsiders for select using (company_id in (select public.role_cos(array['owner','admin'])));

-- the PDF password of an outsider: written by the owner, read only by the job (no grant to anyone signed in, no audit trigger)
create table if not exists public.report_outsider_keys (
  outsider_id uuid primary key references public.report_outsiders(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  pw text not null check (length(pw) between 8 and 64),
  set_by uuid default auth.uid(), set_at timestamptz not null default now()
);
alter table public.report_outsider_keys enable row level security;
revoke all on public.report_outsider_keys from public, anon, authenticated;
create index if not exists report_outsider_keys_co on public.report_outsider_keys(company_id);

-- members' reports: the PDF attached (as before) or a link to the kept copy, opened after signing in
alter table public.companies add column if not exists report_delivery text not null default 'attach';
do $$ begin
  if not exists(select 1 from pg_constraint where conname = 'companies_report_delivery_check') then
    alter table public.companies add constraint companies_report_delivery_check check (report_delivery in ('attach','link')); end if; end $$;

/* ============================ 2. a copy of every report sent ============================ */
create table if not exists public.report_copies (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('day','week','month','quarter','half','year','custom')),
  from_date date not null, to_date date not null,
  to_kind text not null check (to_kind in ('owner','member','request','outsider')),
  ref_id uuid,                                                   -- report_recipients / report_requests / report_outsiders row (null for the owner)
  user_id uuid,                                                  -- the signed-in recipient (owner, member, asker)
  outsider_id uuid references public.report_outsiders(id) on delete set null,
  name text, email text,
  sections text[], branch_id uuid references public.branches(id) on delete set null, dept_id uuid references public.departments(id) on delete set null,
  delivery text not null default 'attach' check (delivery in ('attach','link','pdf_pw')),
  data jsonb not null default '{}',
  -- held: kept with its private link, not e-mailed because the company has no mailbox of its own (the owner sends the link himself)
  status text not null default 'pending' check (status in ('pending','sent','failed','quiet','held')),
  tries int not null default 1,
  token text unique check (token is null or token ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz, revoked_at timestamptz, revoked_by uuid,
  views int not null default 0, last_view_at timestamptz,
  created_at timestamptz not null default now(), sent_at timestamptz
);
create index if not exists report_copies_co on public.report_copies(company_id, created_at desc);
create index if not exists report_copies_user on public.report_copies(user_id, created_at desc);
create index if not exists report_copies_ref on public.report_copies(ref_id, kind, from_date);
alter table public.report_copies enable row level security;
revoke all on public.report_copies from public, anon, authenticated;
grant select on public.report_copies to authenticated;
drop policy if exists rcop_read on public.report_copies;
create policy rcop_read on public.report_copies for select using (company_id in (select public.role_cos(array['owner','admin']))
  or (user_id = (select auth.uid()) and company_id in (select public.my_cos())));

-- the daily report keeps only the recipient's sections (the job filters the e-mail itself; the copy is read later in Waad)
create or replace function public.report_day_pick(d jsonb, secs text[]) returns jsonb
language plpgsql immutable set search_path = public as $$
declare a boolean := secs is null or cardinality(secs) = 0 or 'exec' = any(secs); y jsonb := coalesce(d->'y', '{}'); yp jsonb := coalesce(d->'y_prev', '{}'); k text; keep text[] := '{}';
begin
  if a then return d; end if;
  if 'sales' = any(secs) then keep := keep || array['sales','sales_n']; end if;
  if 'sales' = any(secs) or 'fin' = any(secs) then keep := keep || array['collected','overdue','overdue_n']; end if;
  if 'fin' = any(secs) then keep := keep || array['paid_out','cash']; end if;
  y := (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(y) where key = any(keep));
  yp := (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(yp) where key = any(keep));
  return jsonb_strip_nulls(jsonb_build_object('kind', d->'kind', 'day', d->'day', 'today', d->'today', 'workday', d->'workday', 'holiday', d->'holiday', 'modules', d->'modules', 'y', y, 'y_prev', yp,
    'att', case when 'hr' = any(secs) then d->'att' end,
    'pending', case when 'hr' = any(secs) or 'fin' = any(secs) then d->'pending' end, 'pending_by_kind', case when 'hr' = any(secs) or 'fin' = any(secs) then d->'pending_by_kind' end,
    'alerts', case when 'forecast' = any(secs) then d->'alerts' end));
end $$;

/* ---------- the owner manages outside recipients and the way reports travel ---------- */
create or replace function public.report_outsider_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; s text[]; k text[]; b uuid := nullif(p->>'branch_id', '')::uuid; d uuid := nullif(p->>'dept_id', '')::uuid; em text := lower(btrim(coalesce(p->>'email', '')));
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.premium_on(p_company), false) then raise exception 'التقارير في باقة «ريادة»' using errcode = '42501'; end if;
  s := array(select distinct x from jsonb_array_elements_text(coalesce(p->'sections', '[]')) x order by 1);
  k := array(select distinct x from jsonb_array_elements_text(coalesce(p->'kinds', '[]')) x order by 1);
  if cardinality(s) = 0 or cardinality(k) = 0 then raise exception 'اختر تقريرا واحدا وقسما واحدا على الأقل' using errcode = '22023'; end if;
  if not s <@ array['exec','hr','fin','sales','purch','stock','proj','forecast'] or not k <@ array['week','month','quarter','half','year'] then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  if em !~* '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' then raise exception 'البريد غير صحيح' using errcode = '22023'; end if;
  if b is not null and not exists(select 1 from public.branches where id = b and company_id = p_company) then raise exception 'فرع غير صحيح' using errcode = '22023'; end if;
  if d is not null and not exists(select 1 from public.departments where id = d and company_id = p_company) then raise exception 'قسم غير صحيح' using errcode = '22023'; end if;
  if p_id is null then
    if (select count(*) from public.report_outsiders where company_id = p_company and active) >= 50 then raise exception 'حتى 50 مستلما من خارج النظام' using errcode = '22023'; end if;
    insert into public.report_outsiders(company_id, name, title, email, org, sections, kinds, branch_id, dept_id, delivery, link_days)
    values (p_company, btrim(p->>'name'), nullif(btrim(coalesce(p->>'title', '')), ''), em, coalesce(nullif(p->>'org', ''), 'other'), s, k, b, d,
            coalesce(nullif(p->>'delivery', ''), 'link'), coalesce(nullif(p->>'link_days', '')::int, 30))
    returning id into v;
  else
    update public.report_outsiders set name = btrim(p->>'name'), title = nullif(btrim(coalesce(p->>'title', '')), ''), email = em, org = coalesce(nullif(p->>'org', ''), 'other'),
      sections = s, kinds = k, branch_id = b, dept_id = d, delivery = coalesce(nullif(p->>'delivery', ''), 'link'), link_days = coalesce(nullif(p->>'link_days', '')::int, 30),
      active = coalesce((p->>'active')::boolean, active), updated_at = now()
     where id = p_id and company_id = p_company returning id into v;
    if v is null then raise exception 'المستلم غير موجود' using errcode = '22023'; end if;
  end if;
  return v;
end $$;

create or replace function public.report_outsider_pw_set(p_id uuid, p_pw text) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  select company_id into cid from public.report_outsiders where id = p_id;
  if cid is null or not coalesce(public.has_role(cid, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_pw is null or length(p_pw) < 8 or length(p_pw) > 64 or p_pw !~ '[0-9]' or p_pw !~ '[^0-9]' then raise exception 'كلمة المرور 8 أحرف على الأقل فيها أرقام وحروف' using errcode = '22023'; end if;
  insert into public.report_outsider_keys(outsider_id, company_id, pw) values (p_id, cid, p_pw)
  on conflict (outsider_id) do update set pw = excluded.pw, set_by = (select auth.uid()), set_at = now();
end $$;

create or replace function public.report_outsiders_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(o) - 'sent' || jsonb_build_object('has_pw', exists(select 1 from public.report_outsider_keys k where k.outsider_id = o.id),
      'last_sent', (select max(c.sent_at) from public.report_copies c where c.outsider_id = o.id and c.status = 'sent'),
      'copies', (select count(*) from public.report_copies c where c.outsider_id = o.id and c.status = 'sent'),
      'held', (select count(*) from public.report_copies c where c.outsider_id = o.id and c.status = 'held' and c.revoked_at is null and c.expires_at > now())) order by o.active desc, o.name)
    from public.report_outsiders o where o.company_id = p_company), '[]');
end $$;

create or replace function public.report_delivery_set(p_company uuid, p_mode text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_mode not in ('attach','link') then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  update public.companies set report_delivery = p_mode where id = p_company;
end $$;

/* ---------- the job: what is due for outsiders, the copy made before each e-mail and its outcome ---------- */
create or replace function public.report_outsiders_due() returns table(outsider_id uuid, company_id uuid, company text, name text, email text, org text, kind text, from_date date, to_date date)
language sql stable security definer set search_path = public as $$
  with live as (select c.id, c.name, coalesce(c.fy_end_month, 12) fy from public.companies c join public.company_subscriptions s on s.company_id = c.id
                 where s.status in ('trial','active') and public.premium_on(c.id)),
  lp as (select live.*, p.kind pk, p.from_date a, p.to_date b from live cross join lateral public.report_periods_fy(now(), live.fy) p where p.due and p.kind <> 'day')
  select o.id, lp.id, lp.name, o.name, o.email, o.org, lp.pk, lp.a, lp.b
    from public.report_outsiders o join lp on lp.id = o.company_id and lp.pk = any(o.kinds)
   where o.active and o.sent->>lp.pk is distinct from lp.a::text
     -- five failed tries for a period and it waits for the owner (a wrong address is not retried forever)
     and not exists(select 1 from public.report_copies x where x.ref_id = o.id and x.to_kind = 'outsider' and x.kind = lp.pk and x.from_date = lp.a and x.status = 'failed' and x.tries >= 5)
  limit 500
$$;

-- the report of one due row, kept before it is sent: who receives it, his sections, branch and department, and how it travels
create or replace function public.report_copy_make(p_company uuid, p_kind text, p_from date, p_to date, p_sections text[], p_branch uuid, p_dept uuid, p_to_kind text, p_ref uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb; keep jsonb; u uuid; nm text; em text; dl text; tok text; ex timestamptz; o public.report_outsiders; v uuid; pw text; prv public.report_copies;
begin
  if p_to_kind not in ('owner','member','request','outsider') then raise exception 'نوع المستلم غير صحيح'; end if;
  select report_delivery into dl from public.companies where id = p_company;
  if dl is null then raise exception 'المنشأة غير موجودة'; end if;
  if p_to_kind = 'owner' then select m.user_id into u from public.members m where m.company_id = p_company and m.role = 'owner' limit 1;
  elsif p_to_kind = 'member' then select r.user_id into u from public.report_recipients r where r.id = p_ref and r.company_id = p_company;
  elsif p_to_kind = 'request' then select r.requested_by into u from public.report_requests r where r.id = p_ref and r.company_id = p_company;
  else
    select * into o from public.report_outsiders where id = p_ref and company_id = p_company and active;
    if not found then raise exception 'المستلم غير موجود'; end if;
    if p_kind not in ('week','month','quarter','half','year') then raise exception 'نوع التقرير غير صحيح'; end if;
    -- an outsider's sections, branch and department come from his own row, never from the caller
    p_sections := o.sections; p_branch := o.branch_id; p_dept := o.dept_id; nm := o.name; em := o.email; dl := o.delivery;
    ex := now() + make_interval(days => o.link_days);
    if dl = 'pdf_pw' then select k.pw into pw from public.report_outsider_keys k where k.outsider_id = o.id; if pw is null then dl := 'link'; end if; end if;
    -- a link always exists for an outsider: the e-mail falls back to it when a locked PDF cannot be made
    tok := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  end if;
  if u is not null then
    select coalesce(e.full_name, us.email::text), coalesce(nullif(case when us.email ~* '@(staff|admin)\.waad\.app$' then null else us.email::text end, ''), nullif(e.email, ''))
      into nm, em from auth.users us left join public.members m on m.user_id = us.id and m.company_id = p_company left join public.employees e on e.id = m.employee_id where us.id = u;
  end if;
  d := public.report_for(p_company, p_kind, p_from, p_to, p_sections, p_branch, p_dept);
  keep := case when p_kind = 'day' then public.report_day_pick(d, p_sections) else d end;
  -- a try that failed before is made again in the same row (one copy per recipient and period)
  select * into prv from public.report_copies x where x.company_id = p_company and x.to_kind = p_to_kind and x.kind = p_kind and x.from_date = p_from and x.status in ('pending','failed')
     and x.ref_id is not distinct from p_ref and x.user_id is not distinct from u order by x.created_at desc limit 1;
  if prv.id is not null then
    update public.report_copies set data = keep, to_date = p_to, name = nm, email = em, sections = p_sections, branch_id = p_branch, dept_id = p_dept, delivery = dl, status = 'pending',
           tries = tries + 1, token = coalesce(tok, token), expires_at = ex, created_at = now()
     where id = prv.id returning id, token into v, tok;
  else
    insert into public.report_copies(company_id, kind, from_date, to_date, to_kind, ref_id, user_id, outsider_id, name, email, sections, branch_id, dept_id, delivery, data, token, expires_at)
    values (p_company, p_kind, p_from, p_to, p_to_kind, p_ref, u, o.id, nm, em, p_sections, p_branch, p_dept, dl, keep, tok, ex) returning id into v;
  end if;
  return jsonb_build_object('id', v, 'token', tok, 'delivery', dl, 'expires', ex, 'pw', pw, 'name', nm, 'email', em, 'data', d);
end $$;

-- the job's outcome: sent / failed / quiet (a quiet period sends nothing: the copy keeps no figures); a link that replaced a locked PDF
create or replace function public.report_copy_done(p_id uuid, p_status text, p_delivery text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.report_copies;
begin
  if p_status not in ('sent','failed','quiet','held') or (p_delivery is not null and p_delivery not in ('attach','link','pdf_pw')) then raise exception 'حالة غير صحيحة'; end if;
  update public.report_copies set status = p_status, sent_at = case when p_status = 'sent' then now() end, delivery = coalesce(p_delivery, delivery),
         data = case when p_status = 'quiet' then '{}'::jsonb else data end, token = case when p_status = 'quiet' then null else token end
   where id = p_id and status = 'pending' returning * into c;
  if c.id is not null and c.to_kind = 'outsider' and p_status in ('sent','held') then
    update public.report_outsiders set sent = sent || jsonb_build_object(c.kind, c.from_date::text) where id = c.outsider_id and company_id = c.company_id;
  end if;
  -- the file's password serves one sending: wiped once a locked file left (the owner sets a new one for the next report)
  if c.id is not null and c.to_kind = 'outsider' and p_status = 'sent' and c.delivery = 'pdf_pw' then
    delete from public.report_outsider_keys where outsider_id = c.outsider_id and company_id = c.company_id;
  end if;
end $$;

/* ---------- reading the copies ---------- */
create or replace function public.report_copies_list(p_company uuid, p_kind text default null, p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare full_ boolean := coalesce(public.has_role(p_company, array['owner','admin']), false);
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'kind', c.kind, 'from', c.from_date, 'to', c.to_date, 'to_kind', c.to_kind, 'name', c.name,
      'email', case when full_ then c.email end, 'sections', c.sections, 'branch', (select b.name from public.branches b where b.id = c.branch_id),
      'dept', (select x.name from public.departments x where x.id = c.dept_id), 'delivery', c.delivery, 'status', c.status, 'sent_at', c.sent_at, 'created_at', c.created_at,
      'views', case when full_ then c.views end, 'last_view_at', case when full_ then c.last_view_at end, 'expires_at', c.expires_at, 'revoked_at', c.revoked_at,
      'link', full_ and c.token is not null and c.status in ('sent','held')) order by c.created_at desc)
    from (select * from public.report_copies x where x.company_id = p_company and x.status in ('sent','failed','held') and (full_ or x.user_id = (select auth.uid()))
            and (p_kind is null or x.kind = p_kind) order by x.created_at desc limit least(greatest(coalesce(p_limit, 200), 1), 500)) c), '[]');
end $$;

create or replace function public.report_copy_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.report_copies;
begin
  select * into c from public.report_copies where id = p_id;
  if c.id is null or not (coalesce(public.has_role(c.company_id, array['owner','admin']), false)
      or coalesce(c.user_id = (select auth.uid()), false) and coalesce(public.is_member(c.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('id', c.id, 'kind', c.kind, 'from', c.from_date, 'to', c.to_date, 'to_kind', c.to_kind, 'name', c.name, 'sections', c.sections, 'status', c.status,
    'sent_at', c.sent_at, 'delivery', c.delivery, 'data', c.data, 'company', (select name from public.companies where id = c.company_id),
    'token', case when coalesce(public.has_role(c.company_id, array['owner','admin']), false) and c.status in ('sent','held') and c.revoked_at is null then c.token end, 'expires_at', c.expires_at);
end $$;

create or replace function public.report_copy_revoke(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  select company_id into cid from public.report_copies where id = p_id;
  if cid is null or not coalesce(public.has_role(cid, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.report_copies set revoked_at = now(), revoked_by = (select auth.uid()) where id = p_id and company_id = cid and revoked_at is null;
end $$;

-- an outsider opens his report from the private link: valid while sent, not revoked, not expired and the recipient still active
create or replace function public.report_link_view(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.report_copies; co public.companies;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'رابط غير صحيح'; end if;
  select x.* into c from public.report_copies x join public.report_outsiders o on o.id = x.outsider_id and o.active
   where x.token = p_token and x.status in ('sent','held') and x.revoked_at is null and x.expires_at > now();
  if c.id is null then raise exception 'الرابط غير صالح أو انتهت مدته'; end if;
  begin
    update public.report_copies set views = views + 1, last_view_at = now() where id = c.id;
  exception when others then null;   -- counting a view never stops the reading
  end;
  select * into co from public.companies where id = c.company_id;
  return jsonb_build_object('company', co.name, 'company_en', co.name_en, 'name', c.name, 'kind', c.kind, 'from', c.from_date, 'to', c.to_date, 'sections', c.sections,
    'expires_at', c.expires_at, 'data', c.data);
end $$;

/* ============================ 3. the fully loaded cost of each employee ============================ */
-- Art. 84 award for y years of service at wage w (full award; the resignation fractions of Art. 85 are not applied to an accrual)
create or replace function public.eos_award84(p_wage numeric, p_years numeric) returns numeric
language sql immutable set search_path = public as $$
  select round(coalesce(p_wage, 0) * (least(greatest(coalesce(p_years, 0), 0), 5) * 0.5 + greatest(coalesce(p_years, 0) - 5, 0)), 2)
$$;

create or replace function public.emp_cost_report(p_company uuid, p_from date, p_to date, p_branch uuid default null, p_dept uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[] := public.branch_scope(p_company); rows jsonb;
begin
  if not coalesce(public.pay_read_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 731 then raise exception 'الفترة حتى سنتين' using errcode = '22023'; end if;
  if p_branch is not null and (not exists(select 1 from public.branches where id = p_branch and company_id = p_company) or not (sc is null or p_branch = any(sc))) then
    raise exception 'الفرع خارج الفروع المسموحة لك' using errcode = '42501'; end if;
  if p_dept is not null and not exists(select 1 from public.departments where id = p_dept and company_id = p_company) then raise exception 'قسم غير صحيح' using errcode = '22023'; end if;
  with es as (   -- the staff the caller may see who worked in the period (one set)
    select e.*, greatest(p_from, e.hire_date) s, least(p_to, coalesce(e.end_date, p_to)) t from public.employees e
     where e.company_id = p_company and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_from)
       and (sc is null or coalesce(e.branch_id = any(sc), false)) and (p_branch is null or e.branch_id = p_branch) and (p_dept is null or e.department_id = p_dept)),
  pay as (select l.employee_id id, sum(l.gross + l.arrears + l.overtime + l.bonus) pay, sum(l.employer_gosi) gosi
            from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
           where r.company_id = p_company and r.status <> 'draft' and make_date(r.year, r.month, 1) between date_trunc('month', p_from)::date and p_to and l.employee_id in (select id from es)
           group by 1),
  med as (select m.employee_id id, sum(coalesce(m.premium, 0) * greatest(0, least(p_to, coalesce(m.end_date, p_to)) - greatest(p_from, m.start_date) + 1) / 365.0) med
            from public.insurance_members m where m.company_id = p_company and m.employee_id in (select id from es) and (m.status = 'active' or m.end_date is not null)
           group by 1),
  fee as (select f.employee_id id,
                 sum(x.amt) filter (where f.kind = 'iqama') iqama, sum(x.amt) filter (where f.kind = 'work_permit') wp, sum(x.amt) filter (where f.kind not in ('iqama','work_permit')) other
            from public.gov_fees f
            cross join lateral (select case when f.period_from is not null and f.period_to is not null
                     then f.amount * greatest(0, least(p_to, f.period_to) - greatest(p_from, f.period_from) + 1) / (f.period_to - f.period_from + 1)
                     when f.paid_on between p_from and p_to then f.amount else 0 end amt) x
           where f.company_id = p_company and f.status <> 'void' and f.kind <> 'fine' and f.employee_id in (select id from es)
           group by 1),
  tik as (select t.employee_id id, sum(coalesce(t.amount, t.estimate, 0)) tickets from public.travel_tickets t
           where t.company_id = p_company and t.status = 'issued' and t.issued_on between p_from and p_to and t.employee_id in (select id from es) group by 1)
  select coalesce(jsonb_agg(jsonb_build_object('id', es.id, 'no', es.emp_no, 'name', es.full_name, 'name_en', es.full_name_en, 'dept_id', es.department_id,
      'dept', d.name, 'dept_en', d.name_en, 'branch', b.name, 'saudi', es.is_saudi, 'days', es.t - es.s + 1,
      'pay', round(coalesce(pay.pay, 0), 2), 'gosi', round(coalesce(pay.gosi, 0), 2),
      'eos', round(public.eos_award84(gw.w, (es.t + 1 - es.hire_date) / 365.0) - public.eos_award84(gw.w, (es.s - es.hire_date) / 365.0), 2), 'wage', gw.w,
      'med', round(coalesce(med.med, 0), 2), 'iqama', round(coalesce(fee.iqama, 0), 2), 'wp', round(coalesce(fee.wp, 0), 2), 'fees', round(coalesce(fee.other, 0), 2),
      'tickets', round(coalesce(tik.tickets, 0), 2)) order by d.name nulls last, es.full_name), '[]')
    into rows
    from es join public.employees ee on ee.id = es.id cross join lateral (select public.gross_wage(ee) w) gw
    left join public.departments d on d.id = es.department_id left join public.branches b on b.id = es.branch_id
    left join pay on pay.id = es.id left join med on med.id = es.id left join fee on fee.id = es.id left join tik on tik.id = es.id;
  return jsonb_build_object('from', p_from, 'to', p_to, 'rows', rows);
end $$;

/* ============================ 4. company targets on the dashboards' figures ============================ */
alter table public.kpi_lib add column if not exists period text check (period is null or period in ('month','quarter','year'));
alter table public.kpi_lib add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.kpi_lib add column if not exists dept_id uuid references public.departments(id) on delete set null;
alter table public.kpi_lib add column if not exists kr_id uuid references public.okr_key_results(id) on delete set null;
create index if not exists kpi_lib_kr on public.kpi_lib(kr_id);

-- the dashboards' measures a target can follow (d_*), next to the risk indicators of 0307
create or replace function public.kpi_dash_metrics() returns text[] language sql immutable set search_path = public as $$
  select array['d_sales','d_net_sales','d_profit','d_collections','d_expenses','d_purchases','d_payroll','d_new_hires',
               'd_headcount','d_saudization','d_receivables','d_payables','d_cash','d_overdue','d_stock_value','d_low_stock','d_open_tickets',
               'd_gross_margin','d_wps_on_time']
$$;

create or replace function public.kpi_lib_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.objective_id is not null and not exists(select 1 from public.okr_objectives where id = new.objective_id and company_id = new.company_id) then raise exception 'الهدف ليس في منشأتك'; end if;
  if new.metric <> 'manual' and new.metric not in ('turnover','saudization','overdue_ar','top_customer','it_overdue','findings_overdue','slow_stock','overdue_ap','cash_months','net_margin','payroll_ratio','sales_growth','absence','docs_expired','contracts_expiring',
      'tickets_open','qc_reject','safety_incidents','risk_actions_late','resolutions_late','capa_late','legal_claims') and not (new.metric = any(public.kpi_dash_metrics())) then raise exception 'مقياس غير معروف'; end if;
  -- 0333: a dashboard measure is read over a period; branch, department and key result are the company's own
  if new.metric = any(public.kpi_dash_metrics()) and new.period is null then new.period := 'month'; end if;
  if not (new.metric = any(public.kpi_dash_metrics())) then new.period := null; new.branch_id := null; new.dept_id := null; end if;
  if new.branch_id is not null and not exists(select 1 from public.branches where id = new.branch_id and company_id = new.company_id) then raise exception 'فرع غير صحيح'; end if;
  if new.dept_id is not null and not exists(select 1 from public.departments where id = new.dept_id and company_id = new.company_id) then raise exception 'قسم غير صحيح'; end if;
  if new.kr_id is not null and not exists(select 1 from public.okr_key_results where id = new.kr_id and company_id = new.company_id) then raise exception 'النتيجة الرئيسية ليست في منشأتك'; end if;
  return new;
end $$;

-- the current month, fiscal quarter or fiscal year (companies.fy_end_month) up to a day
create or replace function public.kpi_period(p_company uuid, p_period text, p_at date) returns table(from_date date, end_date date)
language plpgsql stable security definer set search_path = public as $$
declare fe int := coalesce((select fy_end_month from public.companies where id = p_company), 12); fs date; n int;
begin
  if p_period = 'month' then from_date := date_trunc('month', p_at)::date; end_date := (date_trunc('month', p_at) + interval '1 month - 1 day')::date; return next; return; end if;
  fs := make_date(extract(year from p_at)::int, fe % 12 + 1, 1);
  if fs > p_at then fs := (fs - interval '1 year')::date; end if;
  if p_period = 'year' then from_date := fs; end_date := (fs + interval '1 year - 1 day')::date; return next; return; end if;
  n := ((extract(year from p_at) * 12 + extract(month from p_at)) - (extract(year from fs) * 12 + extract(month from fs)))::int / 3;
  from_date := (fs + make_interval(months => n * 3))::date; end_date := (from_date + interval '3 months - 1 day')::date; return next;
end $$;

-- one measure for the caller over a period: null when his dashboards do not show it (dash_metric's own rules, his branches)
create or replace function public.kpi_actual(p_company uuid, p_metric text, p_from date, p_to date, p_branch uuid, p_dept uuid) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[] := public.branch_scope(p_company); r jsonb; a numeric; c numeric; w jsonb;
begin
  if p_metric = 'd_gross_margin' then
    if not (coalesce(public.has_role(p_company, array['owner','admin','finance','accountant']), false) or coalesce(public.fin_can(p_company, 'reports'), false)) then return null; end if;
    if p_branch is not null and not (sc is null or p_branch = any(sc)) then return null; end if;
    select sum(l.amount), sum(l.cost) into a, c from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id
     where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date between p_from and p_to
       and (sc is null or coalesce(i.branch_id = any(sc), false)) and (p_branch is null or i.branch_id = p_branch);
    return case when coalesce(a, 0) <> 0 then round(100 * (a - coalesce(c, 0)) / a, 1) else null end;
  elsif p_metric = 'd_wps_on_time' then
    if not coalesce(public.pay_read_ok(p_company), false) then return null; end if;
    w := public.wps_index(p_company, 36);
    select count(*) filter (where z->>'state' = 'on_time'), count(*) filter (where z->>'state' in ('on_time','late','unpaid')) into a, c
      from jsonb_array_elements(w->'rows') z where z->>'ym' between to_char(p_from, 'YYYY-MM') and to_char(p_to, 'YYYY-MM');
    return case when c > 0 then round(100 * a / c, 1) else null end;
  end if;
  begin
    r := public.dash_metric(p_company, substr(p_metric, 3), p_from, p_to, p_branch, p_dept);
  exception when others then return null;   -- a branch outside his own, a measure he cannot read
  end;
  return case when r is null or r->'value' is null or jsonb_typeof(r->'value') = 'null' then null else (r->>'value')::numeric end;
end $$;

-- the targets on the dashboards: each member sees the figures his dashboards show him; the risk indicators of 0307 stay with the owner
create or replace function public.kpi_board(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare full_ boolean := coalesce(public.has_role(p_company, array['owner','admin']), false); td date := public.riyadh_today(); k public.kpi_lib; pf date; pe date; v numeric; acc jsonb := '[]';
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for k in select * from public.kpi_lib where company_id = p_company and active and (metric = any(public.kpi_dash_metrics()) or full_) order by perspective, name loop
    if k.metric = any(public.kpi_dash_metrics()) then
      select x.from_date, x.end_date into pf, pe from public.kpi_period(p_company, coalesce(k.period, 'month'), td) x;
      v := public.kpi_actual(p_company, k.metric, pf, least(pe, td), k.branch_id, k.dept_id);
      if v is null and not full_ then continue; end if;
    else pf := null; pe := null; v := k.last_value; end if;
    acc := acc || jsonb_build_array(jsonb_build_object('id', k.id, 'name', k.name, 'metric', k.metric, 'perspective', k.perspective, 'unit', k.unit, 'direction', k.direction,
      'target', k.target, 'warn', k.warn, 'period', k.period, 'from', pf, 'end', pe, 'actual', v, 'last_at', case when pf is null then k.last_at end,
      'branch', (select b.name from public.branches b where b.id = k.branch_id), 'dept', (select d.name from public.departments d where d.id = k.dept_id),
      'branch_id', k.branch_id, 'dept_id', k.dept_id, 'kr_id', k.kr_id, 'objective_id', k.objective_id, 'owner_name', k.owner_name,
      'kr', (select jsonb_build_object('title', r.title, 'start', r.start_value, 'target', r.target, 'current', r.current, 'objective', o.title)
               from public.okr_key_results r join public.okr_objectives o on o.id = r.objective_id where r.id = k.kr_id)));
  end loop;
  return jsonb_build_object('today', td, 'rows', acc, 'manage', full_);
end $$;

create or replace function public.kpi_goal_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; m text := p->>'metric';
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m is null or not (m = any(public.kpi_dash_metrics())) then raise exception 'مقياس غير معروف' using errcode = '22023'; end if;
  if nullif(p->>'target', '') is null then raise exception 'اكتب المستهدف' using errcode = '22023'; end if;
  if coalesce(p->>'period', 'month') not in ('month','quarter','year') or coalesce(p->>'direction', 'above') not in ('above','below') then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  if p_id is null then
    insert into public.kpi_lib(company_id, name, perspective, metric, unit, direction, target, warn, period, branch_id, dept_id, kr_id, objective_id, owner_name, active)
    values (p_company, btrim(p->>'name'), coalesce(nullif(p->>'perspective', ''), 'financial'), m, nullif(p->>'unit', ''), coalesce(nullif(p->>'direction', ''), 'above'),
            (p->>'target')::numeric, nullif(p->>'warn', '')::numeric, coalesce(nullif(p->>'period', ''), 'month'), nullif(p->>'branch_id', '')::uuid, nullif(p->>'dept_id', '')::uuid,
            nullif(p->>'kr_id', '')::uuid, nullif(p->>'objective_id', '')::uuid, nullif(btrim(coalesce(p->>'owner_name', '')), ''), coalesce((p->>'active')::boolean, true))
    returning id into v;
  else
    update public.kpi_lib set name = btrim(p->>'name'), perspective = coalesce(nullif(p->>'perspective', ''), perspective), metric = m, unit = nullif(p->>'unit', ''),
      direction = coalesce(nullif(p->>'direction', ''), 'above'), target = (p->>'target')::numeric, warn = nullif(p->>'warn', '')::numeric, period = coalesce(nullif(p->>'period', ''), 'month'),
      branch_id = nullif(p->>'branch_id', '')::uuid, dept_id = nullif(p->>'dept_id', '')::uuid, kr_id = nullif(p->>'kr_id', '')::uuid, objective_id = nullif(p->>'objective_id', '')::uuid,
      owner_name = nullif(btrim(coalesce(p->>'owner_name', '')), ''), active = coalesce((p->>'active')::boolean, active)
     where id = p_id and company_id = p_company returning id into v;
    if v is null then raise exception 'المؤشر غير موجود' using errcode = '22023'; end if;
  end if;
  return v;
end $$;

-- 0307's refresh, now also for the dashboard measures; a linked key result takes the figure as its «current»
create or replace function public.kpi_refresh(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
declare k public.kpi_lib; v numeric; n int := 0; pr record; td date := public.riyadh_today();
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for k in select * from public.kpi_lib where company_id = p_company and active and metric <> 'manual' loop
    if k.metric = any(public.kpi_dash_metrics()) then
      select * into pr from public.kpi_period(p_company, coalesce(k.period, 'month'), td);
      v := public.kpi_actual(p_company, k.metric, pr.from_date, least(pr.end_date, td), k.branch_id, k.dept_id);
    else v := public.kri_metric(p_company, k.metric); end if;
    if v is null then continue; end if;
    insert into public.kpi_values(company_id, kpi_id, value, target) values (p_company, k.id, v, k.target) on conflict (kpi_id, on_date) do update set value = excluded.value, target = excluded.target;
    update public.kpi_lib set last_value = v, last_at = now() where id = k.id and company_id = p_company;
    if k.kr_id is not null then update public.okr_key_results set current = v, updated_at = now() where id = k.kr_id and company_id = p_company; end if;
    n := n + 1;
  end loop;
  return n;
end $$;

/* ============================ guards, audit and grants ============================ */
do $$
declare t text;
begin
  foreach t in array array['report_outsiders','report_outsider_keys','report_copies'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
  -- the recipients' list is audited; the passwords and the copies (their figures) are not copied into the audit log
  drop trigger if exists audit_report_outsiders on public.report_outsiders;
  create trigger audit_report_outsiders after insert or update or delete on public.report_outsiders for each row execute function public.audit_trigger();
end $$;

revoke all on function public.report_day_pick(jsonb, text[]), public.report_outsiders_due(), public.report_copy_make(uuid, text, date, date, text[], uuid, uuid, text, uuid),
  public.report_copy_done(uuid, text, text), public.kpi_actual(uuid, text, date, date, uuid, uuid), public.kpi_period(uuid, text, date), public.eos_award84(numeric, numeric) from public, anon, authenticated;
grant execute on function public.report_outsiders_due(), public.report_copy_make(uuid, text, date, date, text[], uuid, uuid, text, uuid), public.report_copy_done(uuid, text, text) to service_role;
revoke all on function public.report_outsider_save(uuid, uuid, jsonb), public.report_outsider_pw_set(uuid, text), public.report_outsiders_list(uuid), public.report_delivery_set(uuid, text),
  public.report_copies_list(uuid, text, int), public.report_copy_get(uuid), public.report_copy_revoke(uuid), public.emp_cost_report(uuid, date, date, uuid, uuid),
  public.kpi_board(uuid), public.kpi_goal_save(uuid, uuid, jsonb), public.kpi_refresh(uuid), public.kpi_dash_metrics() from public, anon;
grant execute on function public.report_outsider_save(uuid, uuid, jsonb), public.report_outsider_pw_set(uuid, text), public.report_outsiders_list(uuid), public.report_delivery_set(uuid, text),
  public.report_copies_list(uuid, text, int), public.report_copy_get(uuid), public.report_copy_revoke(uuid), public.emp_cost_report(uuid, date, date, uuid, uuid),
  public.kpi_board(uuid), public.kpi_goal_save(uuid, uuid, jsonb), public.kpi_refresh(uuid), public.kpi_dash_metrics() to authenticated;
revoke all on function public.report_link_view(text) from public;
grant execute on function public.report_link_view(text) to anon, authenticated;
notify pgrst, 'reload schema';
