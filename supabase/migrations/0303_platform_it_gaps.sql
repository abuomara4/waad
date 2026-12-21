-- 0303 — shared platform and IT gaps (consultant review 2026-12-21, batch b1: items rated «ناقصة», free, no owner decision needed).
-- Sections:
--   1. personal permissions: who has a personal list missing the job's permissions (the screen shows the full list)
--   2. HR / finance limited to their branches when the owner chooses (members.branch_strict)
--   3. sign-in limited to the company's e-mail domains for management accounts (companies.allowed_domains)
--   4. two-step verification: one-time recovery codes
--   5. password policy set by the company (length, complexity, no reuse of the last N)
--   6. sessions: list my devices, sign out one or all, and the server ends sessions idle beyond the company's limit
--   7. audit log: the caller's IP, more sensitive tables, direct database changes marked, a paged change history for a whole year
--   8. API reads go to the access log
--   9. employee requests: routes by department / branch / grade, a named person, the manager's manager, free step order,
--      escalation to the level above after the deadline, a delegate named in a leave request takes over automatically
--  10. department delegations with an end date
--  11. financial approvals: rules by cost centre / department / currency, bulk decisions, alerts on the phone
--  12. secure temporary links for documents, message templates per document and language, print preferences
--  13. custom fields: more kinds and «required»
--  14. holidays per branch
--  15. data subject rights: export all of one person's data, anonymise a former employee
--  16. status page notes (incidents, maintenance windows)
--  17. IT: access reviews launched on a schedule with reminders, segregation of duties that blocks, phishing drills,
--      changes and tickets linked to a project

/* ================= 1. personal permissions: shown and saved as the full list (no silent drop) ================= */
-- The rule stays as decided in 0112 (a person's own list replaces the job's list). What dropped permissions without notice was the
-- screen: it showed empty boxes. The app now opens a person's list filled with the job's permissions and warns before saving a
-- list that removes any of them. people_perm_gaps lists who has a personal list missing some of the job's current permissions,
-- so HR can review them.
create or replace function public.people_perm_gaps(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','hr']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'missing', x.missing)) from public.members m
    cross join lateral (select array_agg(distinct f.perm order by f.perm) missing from public.finance_permissions f
                         where f.company_id = m.company_id and (f.role = m.role or f.role = any(coalesce(m.extra_roles, '{}')))
                           and not exists(select 1 from public.member_perms p where p.company_id = m.company_id and p.user_id = m.user_id and p.perm = f.perm)) x
   where m.company_id = p_company and x.missing is not null
     and exists(select 1 from public.member_perms p where p.company_id = m.company_id and p.user_id = m.user_id)), '[]');
end $$;
revoke all on function public.people_perm_gaps(uuid) from public, anon;
grant execute on function public.people_perm_gaps(uuid) to authenticated;

/* ================= 2. HR and finance limited to their branches (owner's choice per person) ================= */
-- Before: HR and finance always saw every branch. A large company with HR per region needs HR that sees only its region.
-- members.branch_strict: when set on an HR or finance member with allowed branches, branch_scope returns those branches.
alter table public.members add column if not exists branch_strict boolean not null default false;
create or replace function public.branch_scope(p_company uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select case when not public.is_member(p_company) then '{}'::uuid[]
              when public.has_role(p_company, array['owner','admin']) then null
              when public.has_role(p_company, array['hr','finance'])
                   and not coalesce((select m.branch_strict and cardinality(coalesce(m.branches, '{}')) > 0 from public.members m where m.company_id = p_company and m.user_id = auth.uid()), false) then null
              else (select nullif(m.branches, '{}') from public.members m where m.company_id = p_company and m.user_id = auth.uid()) end
$$;
create or replace function public.member_branch_strict_set(p_company uuid, p_user uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if p_user = (select auth.uid()) then raise exception 'لا تقيّد حسابك بنفسك'; end if;
  update public.members set branch_strict = coalesce(p_on, false) where company_id = p_company and user_id = p_user and role <> 'owner';
  if not found then raise exception 'المستخدم غير موجود في المنشأة'; end if;
end $$;
revoke all on function public.member_branch_strict_set(uuid, uuid, boolean) from public, anon;
grant execute on function public.member_branch_strict_set(uuid, uuid, boolean) to authenticated;

/* ================= 3. management sign-in limited to the company's e-mail domains ================= */
-- A company may list its own domains (e.g. company.com.sa). A management account (any role beyond «employee») whose e-mail is
-- outside them fails aal_ok() — like an account without the required two-step verification (0201) — so a personal Google or
-- Microsoft account cannot hold management rights. Staff logins made by Waad (@staff.waad.app) and the owner are not affected.
alter table public.companies add column if not exists allowed_domains text[] not null default '{}';
create or replace function public.domain_block_me() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.members m join public.companies c on c.id = m.company_id join auth.users u on u.id = m.user_id
                 where m.user_id = (select auth.uid()) and cardinality(c.allowed_domains) > 0 and m.role <> 'owner'
                   and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0)
                   and lower(coalesce(u.email, '')) not like '%@staff.waad.app'
                   and not (lower(split_part(coalesce(u.email, ''), '@', 2)) = any(c.allowed_domains)))
$$;
revoke all on function public.domain_block_me() from public, anon, authenticated;
create or replace function public.aal_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select (coalesce(auth.jwt()->>'aal', 'aal1') = 'aal2'
      or (not exists(select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') and not public.mfa_required_me()))
     and not public.domain_block_me()
$$;
-- why the app shows nothing: the account is outside the company's domains (no aal_ok inside, so it answers)
create or replace function public.domain_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('blocked', public.domain_block_me(),
    'domains', coalesce((select jsonb_agg(distinct d) from public.members m join public.companies c on c.id = m.company_id, unnest(c.allowed_domains) d
                          where m.user_id = (select auth.uid())), '[]'))
$$;
revoke all on function public.domain_state() from public, anon;
grant execute on function public.domain_state() to authenticated;
create or replace function public.allowed_domains_set(p_company uuid, p_domains text[]) returns text[]
language plpgsql security definer set search_path = public as $$
declare ds text[]; me text;
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  ds := array(select distinct lower(btrim(regexp_replace(x, '^.*@', ''))) from unnest(coalesce(p_domains, '{}')) x where btrim(coalesce(x, '')) <> '');
  if exists(select 1 from unnest(ds) d where d !~ '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$') then raise exception 'اكتب النطاق بالشكل company.com.sa'; end if;
  if cardinality(ds) > 10 then raise exception '10 نطاقات على الأكثر'; end if;
  if exists(select 1 from unnest(ds) d where d in ('gmail.com','hotmail.com','outlook.com','yahoo.com','icloud.com','live.com')) then raise exception 'اكتب نطاق منشأتك، لا نطاق بريد عام'; end if;
  select lower(split_part(u.email, '@', 2)) into me from auth.users u where u.id = (select auth.uid());
  if cardinality(ds) > 0 and not public.has_role(p_company, array['owner']) and not (me = any(ds)) then raise exception 'بريدك ليس في هذه النطاقات، فستفقد صلاحياتك: أضف نطاقك أولا'; end if;
  update public.companies set allowed_domains = ds where id = p_company;
  return ds;
end $$;
revoke all on function public.allowed_domains_set(uuid, text[]) from public, anon;
grant execute on function public.allowed_domains_set(uuid, text[]) to authenticated;

/* ================= 4. two-step verification: recovery codes ================= */
-- Ten one-time codes made by the person (with a verified session); only their bcrypt hash is kept. A code used at sign-in removes
-- the account's authenticators so it can set a new one at once (a company that requires the second step asks for it again).
create table if not exists public.mfa_recovery_codes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  code_hash text not null,
  created_at timestamptz not null default now(),
  used_at timestamptz
);
create index if not exists mfa_recovery_codes_user on public.mfa_recovery_codes(user_id) where used_at is null;
alter table public.mfa_recovery_codes enable row level security;
revoke all on public.mfa_recovery_codes from anon, authenticated;
create table if not exists public.mfa_recovery_tries (user_id uuid not null, at timestamptz not null default now());
create index if not exists mfa_recovery_tries_user on public.mfa_recovery_tries(user_id, at);
alter table public.mfa_recovery_tries enable row level security;
revoke all on public.mfa_recovery_tries from anon, authenticated;

create or replace function public.mfa_recovery_make() returns text[]
language plpgsql volatile security definer set search_path = public, extensions as $$
declare out text[] := '{}'; c text; i int;
begin
  if (select auth.uid()) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(auth.jwt()->>'aal', 'aal1') <> 'aal2' then raise exception 'ادخل برمز التحقق أولا، ثم أنشئ رموز الاسترداد'; end if;
  update public.mfa_recovery_codes set used_at = now() where user_id = (select auth.uid()) and used_at is null;   -- the old set stops working
  for i in 1..10 loop
    c := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 5) || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 5));
    insert into public.mfa_recovery_codes(user_id, code_hash) values ((select auth.uid()), crypt(c, gen_salt('bf', 8)));
    out := out || c;
  end loop;
  return out;
end $$;
create or replace function public.mfa_recovery_left() returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.mfa_recovery_codes where user_id = (select auth.uid()) and used_at is null
$$;
-- at sign-in (password done, code missing): a valid recovery code removes the authenticators; five wrong tries an hour at most
create or replace function public.mfa_recovery_use(p_code text) returns boolean
language plpgsql volatile security definer set search_path = public, extensions as $$
declare r public.mfa_recovery_codes; c text := upper(btrim(coalesce(p_code, ''))); cid uuid;
begin
  if (select auth.uid()) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (select count(*) from public.mfa_recovery_tries where user_id = (select auth.uid()) and at > now() - interval '1 hour') >= 5 then
    raise exception 'محاولات كثيرة، حاول بعد ساعة'; end if;
  insert into public.mfa_recovery_tries(user_id) values ((select auth.uid()));
  select * into r from public.mfa_recovery_codes where user_id = (select auth.uid()) and used_at is null and code_hash = crypt(c, code_hash) limit 1;
  if not found then return false; end if;
  update public.mfa_recovery_codes set used_at = now() where id = r.id;
  delete from auth.mfa_factors where user_id = (select auth.uid());
  for cid in select m.company_id from public.members m where m.user_id = (select auth.uid()) loop
    perform public.access_add(cid, (select auth.uid()), null, 'security', null, 'mfa_recovery', 'دخول برمز استرداد التحقق بخطوتين');
  end loop;
  return true;
end $$;
revoke all on function public.mfa_recovery_make(), public.mfa_recovery_left(), public.mfa_recovery_use(text) from public, anon;
grant execute on function public.mfa_recovery_make(), public.mfa_recovery_left(), public.mfa_recovery_use(text) to authenticated;

/* ================= 5. password policy set by the company ================= */
alter table public.companies add column if not exists pw_min_len int not null default 8 check (pw_min_len between 8 and 64);
alter table public.companies add column if not exists pw_complex boolean not null default false;
alter table public.companies add column if not exists pw_history int not null default 0 check (pw_history between 0 and 24);
create table if not exists public.password_history (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  hash text not null,
  at timestamptz not null default now()
);
create index if not exists password_history_user on public.password_history(user_id, at desc);
alter table public.password_history enable row level security;
revoke all on public.password_history from anon, authenticated;

-- the strictest policy of every company the person belongs to
create or replace function public.pw_policy_me() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('min', coalesce(max(c.pw_min_len), 8), 'complex', coalesce(bool_or(c.pw_complex), false), 'history', coalesce(max(c.pw_history), 0))
    from public.members m join public.companies c on c.id = m.company_id where m.user_id = (select auth.uid())
$$;
-- pure rule (tested): what is wrong with a password under a policy; empty = acceptable
create or replace function public.pw_problem(p_pw text, p_min int, p_complex boolean) returns text
language sql immutable set search_path = public as $$
  select case when length(coalesce(p_pw, '')) < greatest(coalesce(p_min, 8), 8) then 'كلمة المرور ' || greatest(coalesce(p_min, 8), 8) || ' أحرف على الأقل'
              when p_complex and not (p_pw ~ '[A-Z]' and p_pw ~ '[a-z]' and p_pw ~ '[0-9]' and p_pw ~ '[^A-Za-z0-9]')
                then 'كلمة المرور تحتاج حرفا كبيرا وحرفا صغيرا ورقما ورمزا'
              when lower(p_pw) ~ '^(.)\1+$' or lower(p_pw) in ('12345678','123456789','1234567890','password','password1','qwerty123','11111111','00000000','abcd1234','waad1234')
                then 'كلمة المرور سهلة التخمين' else '' end
$$;
-- checked before the password is changed: the policy and the last N passwords
create or replace function public.pw_accept(p_pw text) returns void
language plpgsql stable security definer set search_path = public, extensions as $$
declare pol jsonb := public.pw_policy_me(); e text;
begin
  if (select auth.uid()) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  e := public.pw_problem(p_pw, (pol->>'min')::int, (pol->>'complex')::boolean);
  if e <> '' then raise exception '%', e; end if;
  if (pol->>'history')::int > 0 and exists(select 1 from (select h.hash from public.password_history h where h.user_id = (select auth.uid()) order by h.at desc limit (pol->>'history')::int) x
                                            where x.hash = crypt(p_pw, x.hash)) then
    raise exception 'استخدمت كلمة المرور هذه من قبل، اختر غيرها'; end if;
end $$;
-- after the change succeeded: keep its hash (the last 24)
create or replace function public.pw_record(p_pw text) returns void
language plpgsql volatile security definer set search_path = public, extensions as $$
begin
  if (select auth.uid()) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.password_history(user_id, hash) values ((select auth.uid()), crypt(coalesce(p_pw, ''), gen_salt('bf', 8)));
  delete from public.password_history where user_id = (select auth.uid()) and id not in (select id from public.password_history where user_id = (select auth.uid()) order by at desc limit 24);
end $$;
create or replace function public.pw_policy_set(p_company uuid, p_min int, p_complex boolean, p_history int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if coalesce(p_min, 8) not between 8 and 64 then raise exception 'الطول من 8 إلى 64'; end if;
  if coalesce(p_history, 0) not between 0 and 24 then raise exception 'عدد كلمات المرور السابقة من 0 إلى 24'; end if;
  update public.companies set pw_min_len = coalesce(p_min, 8), pw_complex = coalesce(p_complex, false), pw_history = coalesce(p_history, 0) where id = p_company;
end $$;
revoke all on function public.pw_problem(text, int, boolean) from public, anon;
grant execute on function public.pw_problem(text, int, boolean) to authenticated;
revoke all on function public.pw_policy_me(), public.pw_accept(text), public.pw_record(text), public.pw_policy_set(uuid, int, boolean, int) from public, anon;
grant execute on function public.pw_policy_me(), public.pw_accept(text), public.pw_record(text), public.pw_policy_set(uuid, int, boolean, int) to authenticated;

/* ================= 6. sessions: my devices, sign out one or all, idle sessions ended on the server ================= */
create or replace function public.my_sessions() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'created_at', s.created_at, 'last', coalesce(s.refreshed_at::timestamptz, s.updated_at, s.created_at),
           'ua', left(coalesce(s.user_agent, ''), 300), 'ip', host(s.ip), 'current', s.id::text = coalesce(auth.jwt()->>'session_id', '')) order by coalesce(s.refreshed_at::timestamptz, s.updated_at, s.created_at) desc), '[]')
    from auth.sessions s where s.user_id = (select auth.uid())
$$;
create or replace function public.my_session_end(p_id uuid) returns int
language plpgsql volatile security definer set search_path = public as $$
declare n int;
begin
  if (select auth.uid()) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from auth.sessions where user_id = (select auth.uid()) and (p_id is null and id::text <> coalesce(auth.jwt()->>'session_id', '') or id = p_id);
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.my_sessions(), public.my_session_end(uuid) from public, anon;
grant execute on function public.my_sessions(), public.my_session_end(uuid) to authenticated;
-- server job (notify, every 10 minutes): a session of a member of a company with an idle limit that has not been refreshed for the
-- limit plus the access token's hour is ended, so a stored sign-in on a lost or shared device stops working even if the page is closed
create or replace function public.idle_sessions_end() returns int
language plpgsql volatile security definer set search_path = public as $$
declare n int;
begin
  delete from auth.sessions s using (
      select m.user_id, min(c.idle_minutes) mins from public.members m join public.companies c on c.id = m.company_id
       where coalesce(c.idle_minutes, 0) > 0 group by m.user_id) p
   where s.user_id = p.user_id and coalesce(s.refreshed_at::timestamptz, s.updated_at, s.created_at) < now() - make_interval(mins => p.mins + 60);
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.idle_sessions_end() from public, anon, authenticated;

/* ================= 7. audit log: IP, direct database changes, more tables, a paged history ================= */
alter table public.audit_log add column if not exists ip text;
alter table public.audit_log add column if not exists via text check (via is null or via in ('app','server'));
-- who and from where: the caller's IP from the request headers; a change with no signed-in person and no web request (Waad's
-- server jobs, migrations, or anyone using the database password directly) is marked «server» so the company sees it too
create or replace function public.audit_trigger() returns trigger language plpgsql security definer set search_path = public as $$
declare r jsonb; cid uuid; eid text; h json; v_ip text; v_via text;
begin
  if public.purging() then return coalesce(new, old); end if;   -- nothing to log about a company being erased
  r := to_jsonb(coalesce(new, old)) - 'logo' - 'data';
  cid := nullif(r->>'company_id','')::uuid;
  if cid is null and tg_table_name = 'companies' then cid := nullif(r->>'id', '')::uuid; end if;
  eid := coalesce(r->>'id', r->>'code', r->>'user_id');
  begin h := nullif(current_setting('request.headers', true), '')::json; exception when others then h := null; end;
  v_ip := left(nullif(btrim(coalesce(h->>'cf-connecting-ip', split_part(coalesce(h->>'x-forwarded-for', ''), ',', 1), h->>'x-real-ip', '')), ''), 64);
  v_via := case when h is null and auth.uid() is null then 'server' else 'app' end;
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data, ip, via)
  values (cid, auth.uid(), lower(tg_op), tg_table_name, eid,
          case when tg_op = 'UPDATE' then jsonb_build_object('old', to_jsonb(old) - 'logo' - 'data', 'new', to_jsonb(new) - 'logo' - 'data') else r end, v_ip, v_via);
  return coalesce(new, old);
end $$;

-- sensitive tables not yet in the audit log: payroll lines and runs, API keys and webhooks, job permissions, approval rules and
-- routes, governance (board) and internal audit / risk registers, branches, the company's own settings, delegations
do $do$
declare t text;
begin
  for t in select x.table_name from information_schema.tables x
            where x.table_schema = 'public' and x.table_type = 'BASE TABLE'
              and (x.table_name ~ '^(payroll_runs|payroll_lines|api_keys|webhook_endpoints|finance_permissions|appr_rules|workflows|workflow_routes|request_forms|branches|companies|dept_delegations|approval_delegations|doa_rules|period_locks|custom_fields|risks|msg_templates|doc_shares)$'
                   or x.table_name ~ '^gov_' or x.table_name ~ '^audit_(engagements|findings|plans|plan_items|universe|steps|samples|evidence|adjustments|requests|doc_requests|access)$'
                   or x.table_name ~ '^grc_' or x.table_name ~ '^bcm_')
              and x.table_name !~ '(_log|_seen|_hits|_reads|_sent|_usage)$'
              and not exists(select 1 from pg_trigger g join pg_proc p on p.oid = g.tgfoid
                               where g.tgrelid = format('public.%I', x.table_name)::regclass and p.proname = 'audit_trigger') loop
    execute format('create trigger audit_%1$s after insert or update or delete on public.%1$I for each row execute function public.audit_trigger()', t);
  end loop;
end $do$;

-- the change history for any period, a page at a time (the screen and its export read every page): newest first, keyed by
-- (time, id) so a page never repeats or skips a row; with the IP and whether it came through the app or the server
create or replace function public.field_changes_page(p_company uuid, p_from date, p_to date, p_entity text, p_entity_id text,
                                                     p_before_at timestamptz default null, p_before_id bigint default null, p_limit int default 500)
returns table(id bigint, at timestamptz, actor text, action text, entity text, entity_id text, label text, field text, old_value text, new_value text, ip text, via text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare lim int := least(greatest(coalesce(p_limit, 500), 1), 2000);
begin
  perform public.require_role(p_company, array['owner','admin']);
  if p_to - p_from > 400 then raise exception 'الفترة سنة واحدة على الأكثر في كل مرة'; end if;
  return query
  with a as (
    select a.* from public.audit_log a
     where a.company_id = p_company and a.at >= p_from and a.at < p_to + 1
       and (p_entity is null or a.entity = p_entity) and (p_entity_id is null or a.entity_id = p_entity_id)
       and (p_before_at is null or (a.at, a.id) < (p_before_at, coalesce(p_before_id, 9223372036854775807)))
     order by a.at desc, a.id desc limit lim)
  select a.id, a.at, coalesce((select coalesce(e.full_name, u.email) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company
                                left join public.employees e on e.id = m.employee_id where u.id = a.actor limit 1), case when a.via = 'server' then 'خادم وعد / قاعدة البيانات' else '—' end),
         a.action, a.entity, a.entity_id,
         case when a.action = 'update' then coalesce(a.data->'new'->>'full_name', a.data->'new'->>'name', a.data->'new'->>'no', a.data->'new'->>'code', a.data->'new'->>'title')
              else coalesce(a.data->>'full_name', a.data->>'name', a.data->>'no', a.data->>'code', a.data->>'title') end,
         k.key, left(k.ov, 300), left(k.nv, 300), a.ip, a.via
    from a left join lateral (select n.key, o.value #>> '{}' ov, n.value #>> '{}' nv
                                from jsonb_each(coalesce(a.data->'new', '{}'::jsonb)) n left join jsonb_each(coalesce(a.data->'old', '{}'::jsonb)) o on o.key = n.key
                               where a.action = 'update' and o.value is distinct from n.value
                                 and n.key not in ('updated_at','created_at','last_seen_at','last_sign_in_at') and n.key !~ '(token|hash|secret|password|_key$|^data$|^logo$|signature)') k on true
   where a.action <> 'update' or k.key is not null
   order by a.at desc, a.id desc;
end $$;
revoke all on function public.field_changes_page(uuid, date, date, text, text, timestamptz, bigint, int) from public, anon;
grant execute on function public.field_changes_page(uuid, date, date, text, text, timestamptz, bigint, int) to authenticated;

/* ================= 8. API reads go to the access log ================= */
alter table public.access_log drop constraint if exists access_log_kind_check;
alter table public.access_log add constraint access_log_kind_check check (kind in ('employee','payroll','payslip','bank_file','report','file','export','security','api'));
alter function public.api_get(text, text, timestamptz, int, int) rename to api_get_core;
revoke all on function public.api_get_core(text, text, timestamptz, int, int) from public, anon, authenticated;
create or replace function public.api_get(p_key text, p_resource text, p_since timestamptz default null, p_limit int default 100, p_offset int default 0) returns jsonb
language plpgsql security definer set search_path = public as $$
declare res jsonb; k public.api_keys;
begin
  res := public.api_get_core(p_key, p_resource, p_since, p_limit, p_offset);
  select * into k from public.api_keys where key_hash = encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex');
  -- one line per key, resource and ten minutes (access_add merges repeats), the key's name as «who»
  perform public.access_add(k.company_id, k.created_by, 'API: ' || k.name, 'api', null, 'api:' || k.id || ':' || p_resource, p_resource);
  return res;
end $$;
revoke all on function public.api_get(text, text, timestamptz, int, int) from public;
grant execute on function public.api_get(text, text, timestamptz, int, int) to anon, authenticated;

/* ================= 9. employee requests: richer routes ================= */
-- New steps: «n» the manager's manager, «u» a named person. Steps keep the order HR chooses (it was fixed before).
-- A route may differ by department, branch or grade (workflow_routes: the most specific match wins).
alter table public.workflows drop constraint if exists workflows_route_check;
alter table public.workflows add constraint workflows_route_check check (route <@ array['m','n','b','p','h','f','g','u']);
alter table public.workflows add column if not exists step_user uuid references auth.users(id) on delete set null;
alter table public.request_forms drop constraint if exists request_forms_route_check;
alter table public.request_forms add constraint request_forms_route_check check (route <@ array['m','n','b','p','h','f','g','u'] and cardinality(route) between 1 and 8);
alter table public.request_forms add column if not exists step_user uuid references auth.users(id) on delete set null;
alter table public.requests add column if not exists step_user uuid;
alter table public.companies add column if not exists request_escalate_days int check (request_escalate_days is null or request_escalate_days between 1 and 60);

create table if not exists public.workflow_routes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('leave','permit','cert','advance','resign','settle','expense','update','punch','ticket','visa','purchase','trip','overtime','remote','move','custom')),
  department_id uuid references public.departments(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete cascade,
  grade_id uuid references public.job_grades(id) on delete cascade,
  route text[] not null check (route <@ array['m','n','b','p','h','f','g','u'] and cardinality(route) between 1 and 8),
  step_user uuid references auth.users(id) on delete set null,
  note text check (note is null or length(note) <= 200),
  created_at timestamptz not null default now(),
  check (department_id is not null or branch_id is not null or grade_id is not null)
);
create index if not exists workflow_routes_co on public.workflow_routes(company_id, kind);
create index if not exists workflow_routes_dept on public.workflow_routes(department_id);
create index if not exists workflow_routes_branch on public.workflow_routes(branch_id);
create index if not exists workflow_routes_grade on public.workflow_routes(grade_id);
create index if not exists workflow_routes_user on public.workflow_routes(step_user);
alter table public.workflow_routes enable row level security;
drop policy if exists wr_read on public.workflow_routes;
create policy wr_read on public.workflow_routes for select using (company_id in (select public.role_cos(array['owner','admin','hr'])));
revoke all on public.workflow_routes from anon;
revoke insert, update, delete on public.workflow_routes from authenticated;
grant select on public.workflow_routes to authenticated;
drop trigger if exists a0_ro_guard on public.workflow_routes;
create trigger a0_ro_guard before insert or update or delete on public.workflow_routes for each row execute function public.ro_guard();
drop trigger if exists audit_workflow_routes on public.workflow_routes;
create trigger audit_workflow_routes after insert or update or delete on public.workflow_routes for each row execute function public.audit_trigger();

-- pure rule (tested): a chosen route cleaned for one requester
create or replace function public.route_clean(p_route text[], p_has_mgr boolean, p_has_mgr2 boolean, p_has_hrm boolean, p_has_user boolean) returns text[]
language sql immutable set search_path = public as $$
  select coalesce(nullif(array(select s from unnest(p_route) with ordinality x(s, i)
     where s = any(array['m','n','b','p','h','f','g','u'])
       and not (s = 'm' and not p_has_mgr) and not (s = 'n' and not p_has_mgr2) and not (s = 'h' and not p_has_hrm) and not (s = 'u' and not p_has_user)
     order by i), '{}'), array['p'])
$$;

-- check a route given by HR: known steps, none twice, money requests pass finance, transfers pass HR
create or replace function public.route_check(p_kind text, p_route text[], p_user uuid, p_company uuid) returns text[]
language plpgsql stable security definer set search_path = public as $$
declare rt text[] := array(select s from unnest(coalesce(p_route, '{}')) with ordinality x(s, i) where s is not null order by i);
begin
  if cardinality(rt) = 0 then raise exception 'اختر مرحلة اعتماد واحدة على الأقل'; end if;
  if exists(select 1 from unnest(rt) s where not (s = any(array['m','n','b','p','h','f','g','u']))) then raise exception 'مرحلة غير معروفة'; end if;
  if (select count(*) from unnest(rt)) <> (select count(distinct s) from unnest(rt) s) then raise exception 'لا تكرر المرحلة نفسها'; end if;
  if p_kind in ('ticket','advance','expense','settle','purchase','trip') and not ('f' = any(rt)) then raise exception 'هذا الطلب يصرف مبلغاً فلا بد أن يمر على المالية'; end if;
  if p_kind = 'move' and not ('p' = any(rt)) then raise exception 'طلب النقل أو الترقية يمر على الموارد البشرية'; end if;
  if 'u' = any(rt) and (p_user is null or not exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user)) then raise exception 'اختر الشخص المعتمد من مستخدمي منشأتك'; end if;
  return rt;
end $$;
revoke all on function public.route_check(text, text[], uuid, uuid) from public, anon, authenticated;

-- the route of a request type in HR's own order, with the named person
create or replace function public.workflow_set2(p_company uuid, p_kind text, p_route text[], p_user uuid default null) returns text[]
language plpgsql security definer set search_path = public as $$
declare rt text[];
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if p_kind not in ('leave','permit','cert','advance','resign','settle','expense','update','punch','ticket','visa','purchase','trip','overtime','remote','move') then raise exception 'نوع طلب غير معروف'; end if;
  if p_route is null then delete from public.workflows where company_id = p_company and kind = p_kind; return public.default_route(p_kind); end if;
  rt := public.route_check(p_kind, p_route, p_user, p_company);
  insert into public.workflows(company_id, kind, route, step_user) values (p_company, p_kind, rt, case when 'u' = any(rt) then p_user end)
    on conflict (company_id, kind) do update set route = excluded.route, step_user = excluded.step_user;
  return rt;
end $$;
-- a route for part of the company (department / branch / grade); p_id null = new; p_route null = delete
create or replace function public.workflow_route_save(p_company uuid, p_id uuid, p_kind text, p_dept uuid, p_branch uuid, p_grade uuid, p_route text[], p_user uuid, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare rt text[]; rid uuid := p_id;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if p_route is null then delete from public.workflow_routes where id = p_id and company_id = p_company; return null; end if;
  rt := public.route_check(p_kind, p_route, p_user, p_company);
  if p_dept is null and p_branch is null and p_grade is null then raise exception 'حدد القسم أو الفرع أو الدرجة'; end if;
  if p_dept is not null and not exists(select 1 from public.departments d where d.id = p_dept and d.company_id = p_company) then raise exception 'القسم ليس في منشأتك'; end if;
  if p_branch is not null and not exists(select 1 from public.branches b where b.id = p_branch and b.company_id = p_company) then raise exception 'الفرع ليس في منشأتك'; end if;
  if p_grade is not null and not exists(select 1 from public.job_grades g where g.id = p_grade and g.company_id = p_company) then raise exception 'الدرجة ليست في منشأتك'; end if;
  if rid is null then
    insert into public.workflow_routes(company_id, kind, department_id, branch_id, grade_id, route, step_user, note)
    values (p_company, p_kind, p_dept, p_branch, p_grade, rt, case when 'u' = any(rt) then p_user end, nullif(btrim(coalesce(p_note, '')), '')) returning workflow_routes.id into rid;
  else
    update public.workflow_routes set kind = p_kind, department_id = p_dept, branch_id = p_branch, grade_id = p_grade, route = rt,
           step_user = case when 'u' = any(rt) then p_user end, note = nullif(btrim(coalesce(p_note, '')), '') where workflow_routes.id = p_id and company_id = p_company;
    if not found then raise exception 'غير موجود'; end if;
  end if;
  return rid;
end $$;
create or replace function public.request_escalate_set(p_company uuid, p_days int) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  update public.companies set request_escalate_days = p_days where id = p_company;
end $$;
revoke all on function public.workflow_set2(uuid, text, text[], uuid), public.workflow_route_save(uuid, uuid, text, uuid, uuid, uuid, text[], uuid, text), public.request_escalate_set(uuid, int) from public, anon;
grant execute on function public.workflow_set2(uuid, text, text[], uuid), public.workflow_route_save(uuid, uuid, text, uuid, uuid, uuid, text[], uuid, text), public.request_escalate_set(uuid, int) to authenticated;
revoke all on function public.route_clean(text[], boolean, boolean, boolean, boolean) from public, anon;
grant execute on function public.route_clean(text[], boolean, boolean, boolean, boolean) to authenticated;

-- when a request is made: a department / branch / grade route replaces the general one; the named person is kept on the request;
-- steps that do not apply to this requester are dropped (no manager, no manager's manager, no HR manager, no named person)
create or replace function public.requests_route_variant() returns trigger language plpgsql security definer set search_path = public as $$
declare e public.employees; v public.workflow_routes; rt text[]; su uuid; mgr2 uuid; hm uuid;
begin
  if new.status <> 'pending' or new.route is null then return new; end if;
  select * into e from public.employees where id = new.employee_id;
  select * into v from public.workflow_routes w where w.company_id = new.company_id and w.kind = new.kind
     and (w.department_id is null or w.department_id = e.department_id) and (w.branch_id is null or w.branch_id = e.branch_id) and (w.grade_id is null or w.grade_id = e.grade_id)
   order by (w.department_id is not null)::int + (w.branch_id is not null)::int + (w.grade_id is not null)::int desc, w.created_at limit 1;
  if found then
    rt := v.route; su := v.step_user;
    if 'f' = any(new.route) and not ('f' = any(rt)) then   -- a leave with a ticket (or any money) still passes finance, before the GM
      rt := case when 'g' = any(rt) then array_remove(rt, 'g') || array['f','g'] else rt || array['f'] end; end if;
  else
    rt := new.route;
    su := case when new.kind = 'custom' then (select f.step_user from public.request_forms f where f.id::text = new.payload->>'form' and f.company_id = new.company_id)
               else (select w.step_user from public.workflows w where w.company_id = new.company_id and w.kind = new.kind) end;
  end if;
  if not ('n' = any(rt) or 'u' = any(rt)) and v.id is null then return new; end if;   -- nothing new to apply
  select m2.manager_id into mgr2 from public.employees m2 where m2.id = e.manager_id;
  select c.hr_manager into hm from public.companies c where c.id = new.company_id;
  new.route := public.route_clean(rt, e.manager_id is not null, mgr2 is not null, hm is not null, su is not null);
  new.step_user := su;
  if new.step > 0 and new.step >= cardinality(new.route) then new.step := 0; end if;
  return new;
end $$;
revoke all on function public.requests_route_variant() from public, anon, authenticated;
drop trigger if exists a1_requests_route_variant on public.requests;
create trigger a1_requests_route_variant before insert on public.requests for each row execute function public.requests_route_variant();

-- who may act on a step: the 0090 rules plus «n» and «u»
create or replace function public.can_act_self(r public.requests, p text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(r.company_id); is_owner boolean := public.has_role(r.company_id, array['owner']); mgr uuid; mgr2 uuid;
begin
  if me is not null and me = r.employee_id then return false; end if;   -- nobody approves their own request
  if p = 'n' then
    select e.manager_id into mgr from public.employees e where e.id = r.employee_id;
    select e.manager_id into mgr2 from public.employees e where e.id = mgr;
    return (mgr2 is not null and me is not null and mgr2 = me)
        or (is_owner and mgr2 is not null and not exists(select 1 from public.members m where m.company_id = r.company_id and m.employee_id = mgr2));
  end if;
  if p = 'u' then return r.step_user is not null and r.step_user = (select auth.uid()) and public.is_member(r.company_id); end if;
  return case p
    when 'm' then exists(select 1 from public.employees e where e.id = r.employee_id and e.manager_id = me and me is not null)
                  or (is_owner and exists(select 1 from public.employees e where e.id = r.employee_id and e.manager_id is not null
                        and not exists(select 1 from public.members m where m.company_id = r.company_id and m.employee_id = e.manager_id)))
    when 'b' then (public.fin_can(r.company_id, 'purch') and not public.has_role(r.company_id, array['owner','admin','finance']))
                  or (exists(select 1 from public.members m where m.company_id = r.company_id and (m.role = 'accountant' or 'accountant' = any(m.extra_roles)) and
                        exists(select 1 from public.member_perms x where x.company_id = r.company_id and x.user_id = m.user_id and x.perm = 'purch')) is not true
                      and public.has_role(r.company_id, array['owner','admin']))
    when 'p' then public.has_role(r.company_id, array['hr','admin'])
                  or (is_owner and not exists(select 1 from public.members m where m.company_id = r.company_id
                        and (m.role in ('hr','admin') or m.extra_roles && array['hr','admin'])))
    when 'h' then exists(select 1 from public.companies c where c.id = r.company_id and c.hr_manager = auth.uid())
    when 'f' then public.has_role(r.company_id, array['finance'])
                  or (is_owner and not exists(select 1 from public.members m where m.company_id = r.company_id and (m.role = 'finance' or 'finance' = any(m.extra_roles))))
    when 'g' then is_owner
    else false end;
end $$;
revoke all on function public.can_act_self(public.requests, text) from public, anon, authenticated;

-- pure rule (tested): the level above a step for escalation
create or replace function public.step_above(p text) returns text language sql immutable as $$
  select case p when 'm' then 'n' when 'n' then 'g' when 'g' then null else 'g' end
$$;
revoke all on function public.step_above(text) from public, anon;
grant execute on function public.step_above(text) to authenticated;
-- 0135's delegations, plus escalation: a request waiting at a step longer than the company's escalation days may also be
-- decided by the level above (the manager's manager for the manager, the general manager for the others)
create or replace function public.can_act(r public.requests, p text) returns boolean
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); orig text := current_setting('request.jwt.claim.sub', true); d record; ok boolean := false; esc int; up text;
begin
  if public.can_act_self(r, p) then return true; end if;
  if me is null or coalesce(public.my_employee(r.company_id) = r.employee_id, false) then return false; end if;   -- never on one's own request
  for d in select g.from_user from public.approval_delegations g
            where g.company_id = r.company_id and g.to_user = me and public.riyadh_today() between g.from_date and g.to_date loop
    begin
      perform set_config('request.jwt.claim.sub', d.from_user::text, true);   -- decide as the approver who delegated
      ok := public.can_act_self(r, p);
      perform set_config('request.jwt.claim.sub', coalesce(orig, ''), true);
    exception when others then perform set_config('request.jwt.claim.sub', coalesce(orig, ''), true); raise; end;
    if ok then return true; end if;
  end loop;
  select c.request_escalate_days into esc from public.companies c where c.id = r.company_id;
  up := public.step_above(p);
  if esc is not null and up is not null and r.status = 'pending' and p = r.route[r.step + 1]
     and coalesce(r.step_at, r.created_at) < now() - make_interval(days => esc) then
    return public.can_act_self(r, up);
  end if;
  return false;
end $$;
revoke all on function public.can_act(public.requests, text) from public, anon;
grant execute on function public.can_act(public.requests, text) to authenticated;

-- the pending requests the caller may decide now (the server's answer, so the app shows the new steps and escalations too)
create or replace function public.my_actionable_requests(p_company uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(r.id), '{}') from public.requests r
   where r.company_id = p_company and r.status = 'pending' and public.is_member(p_company) and public.can_act(r, r.route[r.step + 1])
$$;
revoke all on function public.my_actionable_requests(uuid) from public, anon;
grant execute on function public.my_actionable_requests(uuid) to authenticated;

-- a leave request may name who decides the requester's approvals while away; once the leave is approved, the delegation starts
-- by itself for the leave's dates (at most 90 days, like any delegation)
create or replace function public.leave_delegate_check() returns trigger language plpgsql security definer set search_path = public as $$
declare who uuid; d uuid;
begin
  d := nullif(new.payload->>'delegate_to', '')::uuid;
  if d is null then return new; end if;
  select m.user_id into who from public.members m where m.company_id = new.company_id and m.employee_id = new.employee_id;
  if who is null or who = d or not exists(select 1 from public.members m where m.company_id = new.company_id and m.user_id = d) then
    raise exception 'اختر زميلا من منشأتك ينوب عنك في الاعتمادات'; end if;
  return new;
exception when invalid_text_representation then raise exception 'اختر زميلا من منشأتك ينوب عنك في الاعتمادات';
end $$;
revoke all on function public.leave_delegate_check() from public, anon, authenticated;
drop trigger if exists leave_delegate_check on public.requests;
create trigger leave_delegate_check before insert on public.requests for each row when (new.kind = 'leave' and new.payload ? 'delegate_to') execute function public.leave_delegate_check();
create or replace function public.leave_delegate_start() returns trigger language plpgsql security definer set search_path = public as $$
declare who uuid; d uuid := nullif(new.payload->>'delegate_to', '')::uuid; f date := coalesce(new.from_date, public.riyadh_today()); t date;
begin
  if d is null or new.status <> 'approved' or old.status = 'approved' then return new; end if;
  select m.user_id into who from public.members m where m.company_id = new.company_id and m.employee_id = new.employee_id;
  if who is null or who = d then return new; end if;
  t := least(coalesce(new.to_date, f), f + 90);
  if t < public.riyadh_today() then return new; end if;
  if not exists(select 1 from public.approval_delegations g where g.company_id = new.company_id and g.from_user = who and g.to_user = d and g.from_date = f) then
    insert into public.approval_delegations(company_id, from_user, to_user, from_date, to_date, note, created_by)
    values (new.company_id, who, d, f, t, 'تلقائي مع اعتماد الإجازة', who);
  end if;
  return new;
end $$;
revoke all on function public.leave_delegate_start() from public, anon, authenticated;
drop trigger if exists leave_delegate_start on public.requests;
create trigger leave_delegate_start after update of status on public.requests for each row when (new.kind = 'leave') execute function public.leave_delegate_start();

/* ================= 10. department delegations end by themselves ================= */
alter table public.dept_delegations add column if not exists until date;
create or replace function public.fin_can(p_company uuid, p_perm text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.aal_ok() and (public.perm_direct(p_company, (select auth.uid()), p_perm)
    or (public.module_on(p_company, public.perm_module(p_perm)) and exists(
      select 1 from public.dept_delegations d join public.members m on m.company_id = d.company_id and m.user_id = d.user_id
       where d.company_id = p_company and d.user_id = (select auth.uid()) and d.perm = p_perm and (d.until is null or d.until >= public.riyadh_today())
         and public.member_live(m.employee_id, m.role))))
$$;
-- the end date of a delegation (and of the view that came with it); null = until withdrawn
create or replace function public.dept_delegate_until(p_company uuid, p_user uuid, p_perm text, p_until date) returns void
language plpgsql security definer set search_path = public as $$
declare view_perm text := case p_perm when 'hr_att_edit' then 'hr_att' when 'hr_pay_prep' then 'hr_pay' end;
begin
  if not public.delegate_ok(p_company, p_user) then raise exception 'لا يمكنك تفويض هذا الشخص: التفويض لموظفي قسمك فقط' using errcode = '42501'; end if;
  if not (p_perm = any(public.delegable_perms(p_company))) then raise exception 'لا يمكنك تفويض صلاحية ليست من قسمك' using errcode = '42501'; end if;
  if p_until is not null and p_until < public.riyadh_today() then raise exception 'تاريخ الانتهاء مضى'; end if;
  if p_until is not null and p_until > public.riyadh_today() + 366 then raise exception 'التفويض سنة على الأكثر'; end if;
  update public.dept_delegations set until = p_until where company_id = p_company and user_id = p_user and perm in (p_perm, coalesce(view_perm, p_perm));
  if not found then raise exception 'فوّض الصلاحية أولا'; end if;
end $$;
revoke all on function public.dept_delegate_until(uuid, uuid, text, date) from public, anon;
grant execute on function public.dept_delegate_until(uuid, uuid, text, date) to authenticated;

/* ================= 11. financial approvals: rules by cost centre, department and currency; bulk decisions; phone alerts ================= */
alter table public.appr_rules add column if not exists cost_center_id uuid references public.cost_centers(id) on delete cascade;
alter table public.appr_rules add column if not exists department_id uuid references public.departments(id) on delete cascade;
alter table public.appr_rules add column if not exists currency text check (currency is null or currency ~ '^[A-Z]{3}$');
create index if not exists appr_rules_cc on public.appr_rules(cost_center_id);
create index if not exists appr_rules_dept on public.appr_rules(department_id);
drop index if exists public.appr_rules_uniq;
create unique index if not exists appr_rules_uniq2 on public.appr_rules(company_id, doc_type, min_amount, coalesce(branch_id, '00000000-0000-0000-0000-000000000000'::uuid),
  coalesce(cost_center_id, '00000000-0000-0000-0000-000000000000'::uuid), coalesce(department_id, '00000000-0000-0000-0000-000000000000'::uuid), coalesce(currency, ''));
alter table public.appr_requests add column if not exists cost_center_id uuid;
alter table public.appr_requests add column if not exists department_id uuid;
alter table public.appr_requests add column if not exists currency text;

create or replace function public.appr_rules_guard2() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.cost_center_id is not null and not exists(select 1 from public.cost_centers c where c.id = new.cost_center_id and c.company_id = new.company_id) then raise exception 'مركز التكلفة ليس في منشأتك'; end if;
  if new.department_id is not null and not exists(select 1 from public.departments d where d.id = new.department_id and d.company_id = new.company_id) then raise exception 'القسم ليس في منشأتك'; end if;
  new.currency := nullif(upper(btrim(coalesce(new.currency, ''))), '');
  return new;
end $$;
revoke all on function public.appr_rules_guard2() from public, anon, authenticated;
drop trigger if exists appr_rules_guard2 on public.appr_rules;
create trigger appr_rules_guard2 before insert or update on public.appr_rules for each row execute function public.appr_rules_guard2();

-- the cost centre and currency of a document (the department is the maker's)
create or replace function public.appr_doc_more(p_table text, p_id uuid, out cost_center_id uuid, out currency text)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_table = 'sales_invoices' then select s.cost_center_id, s.currency into cost_center_id, currency from public.sales_invoices s where s.id = p_id;
  elsif p_table = 'purchase_bills' then select b.cost_center_id, b.currency into cost_center_id, currency from public.purchase_bills b where b.id = p_id;
  elsif p_table = 'purchase_orders' then select o.cost_center_id into cost_center_id from public.purchase_orders o where o.id = p_id;
  elsif p_table = 'payments' then select p.currency into currency from public.payments p where p.id = p_id;
  elsif p_table = 'journal_entries' then select l.cost_center_id into cost_center_id from public.journal_lines l where l.entry_id = p_id and l.cost_center_id is not null order by l.debit desc nulls last limit 1;
  end if;
  currency := nullif(upper(coalesce(currency, '')), '');
end $$;
revoke all on function public.appr_doc_more(text, uuid) from public, anon, authenticated;
create or replace function public.my_dept(p_company uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select e.department_id from public.members m join public.employees e on e.id = m.employee_id where m.company_id = p_company and m.user_id = (select auth.uid())
$$;
revoke all on function public.my_dept(uuid) from public, anon, authenticated;

-- the rule that applies: amount band first, then the most specific match (branch, cost centre, department, currency)
create or replace function public.appr_rule_for_x(p_company uuid, p_type text, p_amount numeric, p_branch uuid, p_cc uuid, p_dept uuid, p_cur text) returns public.appr_rules
language sql stable security definer set search_path = public as $$
  select r.* from public.appr_rules r where r.company_id = p_company and r.doc_type = p_type and r.active and p_amount > r.min_amount
     and (r.branch_id is null or r.branch_id = p_branch) and (r.cost_center_id is null or r.cost_center_id = p_cc)
     and (r.department_id is null or r.department_id = p_dept) and (r.currency is null or r.currency = coalesce(p_cur, 'SAR'))
   order by (r.branch_id is not null)::int + (r.cost_center_id is not null)::int + (r.department_id is not null)::int + (r.currency is not null)::int desc, r.min_amount desc limit 1
$$;
revoke all on function public.appr_rule_for_x(uuid, text, numeric, uuid, uuid, uuid, text) from public, anon, authenticated;

-- the gate (0275) with the richer rule match; the detail carries cost centre, department and currency to appr_submit
create or replace function public.appr_gate() returns trigger language plpgsql security definer set search_path = public as $$
declare d record; xm record; rq uuid; r public.appr_rules; rep boolean; dp uuid;
begin
  if (select auth.uid()) is null then return null; end if;
  rep := tg_table_name = 'credit_notes' and coalesce(current_setting('waad.cn_rep', true), '') = txid_current()::text;
  if not rep and not exists(select 1 from public.appr_rules x where x.company_id = new.company_id and x.active) then return null; end if;
  if tg_op = 'UPDATE' and coalesce((to_jsonb(new)->>tg_argv[0])::numeric, 0) <= coalesce((to_jsonb(old)->>tg_argv[0])::numeric, 0) then return null; end if;
  select * into d from public.appr_doc_of(tg_table_name, new.id);
  if d.doc_type is null then return null; end if;
  select * into xm from public.appr_doc_more(tg_table_name, new.id);
  dp := public.my_dept(d.company_id);
  r := public.appr_rule_for_x(d.company_id, d.doc_type, d.amount, d.branch_id, xm.cost_center_id, dp, xm.currency);
  if r.id is null and not rep then return null; end if;
  if exists(select 1 from public.appr_requests q where q.company_id = d.company_id and q.doc_id = new.id and q.status = 'done' and q.amount + 0.01 >= d.amount) then return null; end if;
  rq := nullif(current_setting('waad.appr_req', true), '')::uuid;
  if rq is not null and exists(select 1 from public.appr_requests q where q.id = rq and q.company_id = d.company_id and q.doc_type = d.doc_type and q.status = 'approved' and q.amount + 0.01 >= d.amount) then
    update public.appr_requests set status = 'done', doc_id = new.id, done_at = now() where id = rq;
    return null;
  end if;
  raise exception 'WAAD_APPR' using detail = jsonb_build_object('type', d.doc_type, 'amount', d.amount, 'branch', d.branch_id, 'cc', xm.cost_center_id, 'dept', dp, 'cur', xm.currency)::text,
    hint = 'يحتاج هذا المستند اعتمادا قبل إصداره';
end $$;
revoke all on function public.appr_gate() from public, anon, authenticated;

create or replace function public.appr_submit(p_company uuid, p_rpc text, p_args jsonb, p_title text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare q text := public.appr_call_sql(p_rpc); m text; det text; d jsonb; r public.appr_rules; id uuid; no text; dup public.appr_requests; st jsonb;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if q is null then raise exception 'هذا المستند يتجاوز حد الاعتماد، أنشئه من شاشته المعتادة ليُرسل للاعتماد'; end if;
  begin
    execute q using p_company, p_args;
    set constraints all immediate;
    raise exception 'WAAD_PROBE_OK';
  exception when others then
    get stacked diagnostics m = message_text, det = pg_exception_detail;
  end;
  set constraints all deferred;
  if m = 'WAAD_PROBE_OK' then raise exception 'هذا المستند لا يحتاج اعتمادا، احفظه مباشرة'; end if;
  if m is distinct from 'WAAD_APPR' then raise exception '%', m; end if;
  d := det::jsonb;
  r := public.appr_rule_for_x(p_company, d->>'type', (d->>'amount')::numeric, nullif(d->>'branch', '')::uuid, nullif(d->>'cc', '')::uuid, nullif(d->>'dept', '')::uuid, nullif(d->>'cur', ''));
  select * into dup from public.appr_requests where company_id = p_company and maker = (select auth.uid()) and rpc = p_rpc and args = p_args and status in ('pending','approved') limit 1;
  if found then return jsonb_build_object('id', dup.id, 'no', dup.no, 'type', dup.doc_type, 'amount', dup.amount, 'again', true); end if;
  if r.id is not null then st := public.appr_expand(p_company, (select auth.uid()), r.steps);
  elsif p_rpc = 'cn_rep_post' then st := public.appr_cn_steps(p_company, (select auth.uid()), nullif(d->>'branch', '')::uuid);
  else raise exception 'هذا المستند لا يحتاج اعتمادا، احفظه مباشرة'; end if;
  no := public.next_doc_no(p_company, 'AP');
  insert into public.appr_requests(company_id, no, doc_type, amount, title, rpc, args, maker, maker_name, steps, branch_id, escalate_hours, cost_center_id, department_id, currency)
  values (p_company, no, d->>'type', (d->>'amount')::numeric, nullif(btrim(coalesce(p_title, '')), ''), p_rpc, p_args, (select auth.uid()), public.signer_name(p_company),
          st, nullif(d->>'branch', '')::uuid, r.escalate_hours, nullif(d->>'cc', '')::uuid, nullif(d->>'dept', '')::uuid, nullif(d->>'cur', ''))
  returning appr_requests.id into id;
  return jsonb_build_object('id', id, 'no', no, 'type', d->>'type', 'amount', (d->>'amount')::numeric);
end $$;
revoke all on function public.appr_submit(uuid, text, jsonb, text) from public, anon;
grant execute on function public.appr_submit(uuid, text, jsonb, text) to authenticated;

-- several documents approved (or rejected with one reason) at once; each is decided on its own, a refused one does not stop the rest
create or replace function public.appr_act_many(p_ids uuid[], p_ok boolean, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i uuid; ok int := 0; bad jsonb := '[]'; m text;
begin
  if (select auth.uid()) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cardinality(coalesce(p_ids, '{}')) > 200 then raise exception '200 مستند على الأكثر في المرة'; end if;
  foreach i in array coalesce(p_ids, '{}') loop
    begin
      perform public.appr_act(i, p_ok, p_note);
      ok := ok + 1;
    exception when others then
      get stacked diagnostics m = message_text;
      bad := bad || jsonb_build_object('id', i, 'no', (select q.no from public.appr_requests q where q.id = i), 'error', m);
    end;
  end loop;
  return jsonb_build_object('done', ok, 'failed', bad);
end $$;
revoke all on function public.appr_act_many(uuid[], boolean, text) from public, anon;
grant execute on function public.appr_act_many(uuid[], boolean, text) to authenticated;

-- phone alerts for financial approvals (the notify job sends them with the other notifications): a document waiting for me,
-- and — for the owner and the system admin — a document past its escalation hours
create or replace function public.appr_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language plpgsql security definer set search_path = public, auth as $$
declare u record; since timestamptz;
begin
  for u in select s.user_id, min(s.created_at) as first_at from public.push_subscriptions s group by s.user_id loop
    since := greatest(u.first_at, now() - interval '2 days');
    perform set_config('request.jwt.claim.sub', u.user_id::text, true);
    perform set_config('request.jwt.claims', '{"aal":"aal2"}', true);   -- the job has no sign-in: judge the person's roles as when signed in
    return query
    select u.user_id, 'appr:' || p.id || ':' || p.step || case when p.escalate_hours is not null and now() > p.step_at + make_interval(hours => p.escalate_hours) then ':x' else '' end,
           case when p.escalate_hours is not null and now() > p.step_at + make_interval(hours => p.escalate_hours) then 'مستند مالي تجاوز مهلة الاعتماد' else 'مستند مالي بانتظار اعتمادك' end,
           p.no || ' — ' || public.appr_type_ar(p.doc_type) || ' — ' || to_char(p.amount, 'FM999,999,999,990.00') || ' ريال', '#/docappr?appr=' || p.id
      from public.appr_requests p join public.members m on m.company_id = p.company_id and m.user_id = u.user_id
     where p.status = 'pending' and p.step_at > since - interval '30 days' and public.appr_can_act(p)
       and not exists(select 1 from public.push_sent x where x.user_id = u.user_id
                       and x.key = 'appr:' || p.id || ':' || p.step || case when p.escalate_hours is not null and now() > p.step_at + make_interval(hours => p.escalate_hours) then ':x' else '' end);
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
end $$;
revoke all on function public.appr_push_due() from public, anon, authenticated;

/* ================= 12. documents to outside parties: secure temporary links, message templates, print preferences ================= */
-- A document (invoice, purchase order, statement, progress bill, letter) is sent as a private link that opens a read-only copy
-- of exactly what was printed, until it expires (1–30 days) or is withdrawn. The token is a random UUID; the copy is HTML
-- rendered in a sandboxed frame (no scripts run). WhatsApp and e-mail links cannot carry an attachment, so the link is the free way.
create table if not exists public.doc_shares (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  token uuid not null unique default gen_random_uuid(),
  kind text not null check (kind ~ '^[a-z_]{2,30}$'),
  title text not null check (length(btrim(title)) between 2 and 200),
  html text check (length(html) <= 1500000),
  created_by uuid default auth.uid(), created_by_name text,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  revoked_at timestamptz,
  views int not null default 0, last_view_at timestamptz
);
create index if not exists doc_shares_co on public.doc_shares(company_id, created_at desc);
alter table public.doc_shares enable row level security;
drop policy if exists ds_read on public.doc_shares;
create policy ds_read on public.doc_shares for select using (created_by = (select auth.uid()) or company_id in (select public.role_cos(array['owner','admin'])));
revoke all on public.doc_shares from anon;
revoke insert, update, delete on public.doc_shares from authenticated;
grant select (id, company_id, kind, title, created_by, created_by_name, created_at, expires_at, revoked_at, views, last_view_at) on public.doc_shares to authenticated;
drop trigger if exists a0_ro_guard on public.doc_shares;
create trigger a0_ro_guard before insert or update or delete on public.doc_shares for each row execute function public.ro_guard();

create or replace function public.doc_share_create(p_company uuid, p_kind text, p_title text, p_html text, p_days int default 7) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.doc_shares;
begin
  if not public.has_role(p_company, array['owner','admin','hr','finance','manager','accountant','storekeeper','sales','purch']) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_days, 7) not between 1 and 30 then raise exception 'مدة الرابط من يوم إلى 30 يوما'; end if;
  if length(coalesce(p_html, '')) < 20 then raise exception 'المستند فارغ'; end if;
  if (select count(*) from public.doc_shares where company_id = p_company and created_at > now() - interval '1 hour') >= 200 then raise exception 'روابط كثيرة في ساعة واحدة، حاول لاحقا'; end if;
  insert into public.doc_shares(company_id, kind, title, html, created_by_name, expires_at)
  values (p_company, coalesce(nullif(p_kind, ''), 'doc'), left(btrim(p_title), 200), p_html, public.signer_name(p_company), now() + make_interval(days => coalesce(p_days, 7)))
  returning * into r;
  return jsonb_build_object('id', r.id, 'token', r.token, 'expires_at', r.expires_at);
end $$;
create or replace function public.doc_share_revoke(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.doc_shares set revoked_at = now(), html = null
   where id = p_id and revoked_at is null and (created_by = (select auth.uid()) or company_id in (select public.role_cos(array['owner','admin'])));
  if not found then raise exception 'غير موجود' using errcode = '42501'; end if;
end $$;
-- the outside party opens the link (no sign-in): the copy, the company's name, and when it expires
create or replace function public.doc_share_get(p_token uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.doc_shares;
begin
  select * into r from public.doc_shares where token = p_token;
  if not found or r.revoked_at is not null or r.expires_at < now() or r.html is null then return jsonb_build_object('ok', false); end if;
  update public.doc_shares set views = views + 1, last_view_at = now() where id = r.id;
  return jsonb_build_object('ok', true, 'title', r.title, 'html', r.html, 'expires_at', r.expires_at,
    'company', (select c.name from public.companies c where c.id = r.company_id));
end $$;
-- the job clears expired copies (the row stays as the record that a link was sent)
create or replace function public.doc_shares_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update public.doc_shares set html = null where html is not null and (expires_at < now() - interval '1 day' or revoked_at is not null);
  get diagnostics n = row_count; return n;
end $$;
revoke all on function public.doc_share_create(uuid, text, text, text, int), public.doc_share_revoke(uuid) from public, anon;
grant execute on function public.doc_share_create(uuid, text, text, text, int), public.doc_share_revoke(uuid) to authenticated;
revoke all on function public.doc_share_get(uuid) from public;
grant execute on function public.doc_share_get(uuid) to anon, authenticated;
revoke all on function public.doc_shares_sweep() from public, anon, authenticated;

-- message templates per document type and language, in the company's own words ({name} {no} {amount} {due} {link} {company})
create table if not exists public.msg_templates (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  doc_type text not null check (doc_type in ('invoice','quote','order','po','statement','progress','letter','receipt','reminder','general')),
  lang text not null default 'ar' check (lang in ('ar','en')),
  subject text check (subject is null or length(subject) <= 200),
  body text not null check (length(btrim(body)) between 5 and 2000),
  updated_by_name text, updated_at timestamptz not null default now(),
  unique (company_id, doc_type, lang)
);
alter table public.msg_templates enable row level security;
drop policy if exists mt_read on public.msg_templates;
create policy mt_read on public.msg_templates for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance','accountant','storekeeper','sales','purch','manager'])));
drop policy if exists mt_write on public.msg_templates;
create policy mt_write on public.msg_templates for all using (company_id in (select public.role_cos(array['owner','admin','finance'])))
  with check (company_id in (select public.role_cos(array['owner','admin','finance'])));
revoke all on public.msg_templates from anon;
grant select, insert, update, delete on public.msg_templates to authenticated;
drop trigger if exists a0_ro_guard on public.msg_templates;
create trigger a0_ro_guard before insert or update or delete on public.msg_templates for each row execute function public.ro_guard();
drop trigger if exists audit_msg_templates on public.msg_templates;
create trigger audit_msg_templates after insert or update or delete on public.msg_templates for each row execute function public.audit_trigger();

-- print preferences: accent colour, logo place, footer line, Hijri date beside Gregorian, a classification label (e.g. «سري»)
alter table public.companies add column if not exists print_prefs jsonb not null default '{}'::jsonb;
create or replace function public.print_prefs_set(p_company uuid, p_prefs jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p jsonb := coalesce(p_prefs, '{}');
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'للمالك ومدير النظام والمالية' using errcode = '42501'; end if;
  if jsonb_typeof(p) <> 'object' then raise exception 'إعدادات غير صحيحة'; end if;
  p := jsonb_strip_nulls(jsonb_build_object(
    'color', case when p->>'color' ~ '^#[0-9A-Fa-f]{6}$' then p->>'color' end,
    'logo', case when p->>'logo' in ('start','center','end','none') then p->>'logo' end,
    'footer', nullif(left(btrim(coalesce(p->>'footer', '')), 300), ''),
    'hijri', case when jsonb_typeof(p->'hijri') = 'boolean' then p->'hijri' end,
    'label', nullif(left(btrim(coalesce(p->>'label', '')), 40), ''),
    'paper', case when p->>'paper' in ('A4','A5','Letter') then p->>'paper' end,
    'font', case when (p->>'font') ~ '^(12|13|14|15|16)$' then (p->>'font')::int end,
    'ids', case when jsonb_typeof(p->'ids') = 'boolean' then p->'ids' end));
  update public.companies set print_prefs = p where id = p_company;
  return p;
end $$;
revoke all on function public.print_prefs_set(uuid, jsonb) from public, anon;
grant execute on function public.print_prefs_set(uuid, jsonb) to authenticated;

/* ================= 13. custom fields: more kinds, «required», projects and fixed assets ================= */
alter table public.custom_fields drop constraint if exists custom_fields_kind_check;
alter table public.custom_fields add constraint custom_fields_kind_check check (kind in ('text','number','date','select','yesno','longtext','email','phone'));
alter table public.custom_fields add column if not exists required boolean not null default false;
alter table public.custom_fields drop constraint if exists custom_fields_entity_check;
alter table public.custom_fields add constraint custom_fields_entity_check check (entity in ('employee','party','item','project','asset'));
alter table public.projects add column if not exists custom jsonb not null default '{}';
alter table public.fixed_assets add column if not exists custom jsonb not null default '{}';

/* ================= 15. data subject rights: everything about one person, and anonymising a former employee ================= */
-- every row that names the employee (any company table with an employee_id column), as one JSON file the person can receive
create or replace function public.dsr_export(p_company uuid, p_emp uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t text; out jsonb := '{}'; rows jsonb;
begin
  if not public.has_role(p_company, array['owner','admin','hr']) then raise exception 'للمالك ومدير النظام والموارد البشرية' using errcode = '42501'; end if;
  if not exists(select 1 from public.employees e where e.id = p_emp and e.company_id = p_company) then raise exception 'الموظف ليس في منشأتك'; end if;
  if not public.emp_branch_ok(p_company, p_emp) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  out := jsonb_build_object('employee', (select to_jsonb(e) - 'photo' from public.employees e where e.id = p_emp));
  for t in select c.table_name from information_schema.columns c join information_schema.tables x using (table_schema, table_name)
            where c.table_schema = 'public' and c.column_name = 'employee_id' and x.table_type = 'BASE TABLE'
              and exists(select 1 from information_schema.columns k where k.table_schema = 'public' and k.table_name = c.table_name and k.column_name = 'company_id')
              and c.table_name not in ('audit_log','access_log','zatca_unit_secrets')
            order by 1 loop
    execute format('select coalesce(jsonb_agg(to_jsonb(x) - ''data'' - ''path'' - ''photo''), ''[]'') from (select * from public.%I where company_id = $1 and employee_id = $2 limit 5000) x', t)
      into rows using p_company, p_emp;
    if jsonb_array_length(rows) > 0 then out := out || jsonb_build_object(t, rows); end if;
  end loop;
  perform public.access_add(p_company, (select auth.uid()), null, 'export', p_emp, 'dsr', 'تصدير بيانات شخص (طلب صاحب البيانات)');
  return jsonb_build_object('exported_at', now(), 'tables', out);
end $$;
-- a former employee's identifying details are replaced (name → «موظف سابق N»; ID, phone, e-mail, IBAN, address, birth date,
-- passport and photo cleared). Amounts, dates and documents stay, so payroll, accounts and legal records still add up.
create table if not exists public.dsr_actions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid, emp_no text,
  action text not null check (action in ('export','anonymize','correct')),
  reason text not null check (length(btrim(reason)) between 5 and 500),
  by_user uuid default auth.uid(), by_name text,
  at timestamptz not null default now()
);
create index if not exists dsr_actions_co on public.dsr_actions(company_id, at desc);
alter table public.dsr_actions enable row level security;
drop policy if exists dsra_read on public.dsr_actions;
create policy dsra_read on public.dsr_actions for select using (company_id in (select public.role_cos(array['owner','admin'])));
revoke all on public.dsr_actions from anon;
revoke insert, update, delete on public.dsr_actions from authenticated;
grant select on public.dsr_actions to authenticated;
drop trigger if exists dsr_actions_immutable on public.dsr_actions;
create trigger dsr_actions_immutable before update or delete on public.dsr_actions for each row when (not public.purging()) execute function public.block_change();
drop trigger if exists a0_ro_guard on public.dsr_actions;
create trigger a0_ro_guard before insert or update or delete on public.dsr_actions for each row execute function public.ro_guard();

create or replace function public.dsr_anonymize(p_company uuid, p_emp uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare e public.employees; c text; sets text := '';
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  select * into e from public.employees where id = p_emp and company_id = p_company for update;
  if not found then raise exception 'الموظف ليس في منشأتك'; end if;
  if e.end_date is null or e.end_date >= public.riyadh_today() then raise exception 'لا يُخفى إلا موظف انتهت خدمته'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب الطلب ومرجعه'; end if;
  if exists(select 1 from public.members m where m.company_id = p_company and m.employee_id = p_emp) then raise exception 'احذف دخول الموظف من «المستخدمون والدعوات» أولا'; end if;
  for c in select k.column_name from information_schema.columns k
            where k.table_schema = 'public' and k.table_name = 'employees' and k.is_nullable = 'YES'
              and k.column_name in ('full_name_en','national_id','phone','email','iban','address','birth_date','passport_no','border_no','photo','home_address','emergency_name',
                                    'emergency_phone','personal_email','id_expiry','passport_expiry','marital_status','bank_name') loop
    sets := sets || format(', %I = null', c);
  end loop;
  execute format('update public.employees set full_name = %L, custom = ''{}''::jsonb %s where id = $1 and company_id = $2', 'موظف سابق ' || e.emp_no, sets) using p_emp, p_company;
  insert into public.dsr_actions(company_id, employee_id, emp_no, action, reason, by_name) values (p_company, p_emp, e.emp_no, 'anonymize', btrim(p_reason), public.signer_name(p_company));
end $$;
create or replace function public.dsr_log(p_company uuid, p_emp uuid, p_action text, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','hr']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_action not in ('export','correct') then raise exception 'إجراء غير معروف'; end if;
  insert into public.dsr_actions(company_id, employee_id, emp_no, action, reason, by_name)
  values (p_company, p_emp, (select e.emp_no from public.employees e where e.id = p_emp and e.company_id = p_company), p_action, btrim(coalesce(p_reason, '')), public.signer_name(p_company));
end $$;
revoke all on function public.dsr_export(uuid, uuid), public.dsr_anonymize(uuid, uuid, text), public.dsr_log(uuid, uuid, text, text) from public, anon;
grant execute on function public.dsr_export(uuid, uuid), public.dsr_anonymize(uuid, uuid, text), public.dsr_log(uuid, uuid, text, text) to authenticated;

/* ================= 16. status page: incidents and maintenance windows ================= */
create table if not exists public.platform_status_notes (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('incident','maintenance')),
  title_ar text not null check (length(btrim(title_ar)) between 3 and 200), title_en text check (title_en is null or length(title_en) <= 200),
  body_ar text check (body_ar is null or length(body_ar) <= 2000), body_en text check (body_en is null or length(body_en) <= 2000),
  starts_at timestamptz not null, ends_at timestamptz, resolved_at timestamptz,
  created_at timestamptz not null default now(),
  check (ends_at is null or ends_at >= starts_at)
);
alter table public.platform_status_notes enable row level security;
revoke all on public.platform_status_notes from anon, authenticated;
-- public: the last 90 days and anything planned
create or replace function public.status_notes() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('kind', n.kind, 'title_ar', n.title_ar, 'title_en', n.title_en, 'body_ar', n.body_ar, 'body_en', n.body_en,
           'starts_at', n.starts_at, 'ends_at', n.ends_at, 'resolved_at', n.resolved_at) order by n.starts_at desc), '[]')
    from public.platform_status_notes n where n.starts_at > now() - interval '90 days' or n.ends_at > now()
$$;
create or replace function public.platform_status_note_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare nid uuid := nullif(p->>'id', '')::uuid;
begin
  perform public.platform_guard();
  if nid is null then
    insert into public.platform_status_notes(kind, title_ar, title_en, body_ar, body_en, starts_at, ends_at, resolved_at)
    values (p->>'kind', p->>'title_ar', nullif(p->>'title_en', ''), nullif(p->>'body_ar', ''), nullif(p->>'body_en', ''), (p->>'starts_at')::timestamptz,
            nullif(p->>'ends_at', '')::timestamptz, nullif(p->>'resolved_at', '')::timestamptz) returning platform_status_notes.id into nid;
  else
    update public.platform_status_notes set kind = p->>'kind', title_ar = p->>'title_ar', title_en = nullif(p->>'title_en', ''), body_ar = nullif(p->>'body_ar', ''),
           body_en = nullif(p->>'body_en', ''), starts_at = (p->>'starts_at')::timestamptz, ends_at = nullif(p->>'ends_at', '')::timestamptz,
           resolved_at = nullif(p->>'resolved_at', '')::timestamptz where platform_status_notes.id = nid;
  end if;
  return nid;
end $$;
create or replace function public.platform_status_notes_list() returns setof public.platform_status_notes
language plpgsql stable security definer set search_path = public as $$
begin perform public.platform_guard(); return query select * from public.platform_status_notes order by starts_at desc limit 200; end $$;
-- signed-in users see a planned maintenance window from 3 days before it starts until it ends
create or replace function public.my_maintenance() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('title_ar', n.title_ar, 'title_en', n.title_en, 'starts_at', n.starts_at, 'ends_at', n.ends_at) order by n.starts_at), '[]')
    from public.platform_status_notes n where (select auth.uid()) is not null and n.kind = 'maintenance'
     and n.starts_at < now() + interval '3 days' and coalesce(n.ends_at, n.starts_at + interval '4 hours') > now() and n.resolved_at is null
$$;
revoke all on function public.status_notes() from public;
grant execute on function public.status_notes() to anon, authenticated;
revoke all on function public.platform_status_note_save(jsonb), public.platform_status_notes_list(), public.my_maintenance() from public, anon;
grant execute on function public.platform_status_note_save(jsonb), public.platform_status_notes_list(), public.my_maintenance() to authenticated;

/* ================= 17. IT: scheduled access reviews, blocking segregation of duties, phishing drills, project links ================= */
-- 17a. access reviews launched by themselves every 3, 6 or 12 months; reviewers reminded on the phone near and after the due date
alter table public.it_settings add column if not exists review_every_months int check (review_every_months is null or review_every_months in (3, 6, 12));
alter table public.it_settings add column if not exists review_days int not null default 14 check (review_days between 3 and 60);
alter table public.it_settings add column if not exists review_last_auto date;
create or replace function public.it_review_schedule_set(p_company uuid, p_months int, p_days int) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  if p_months is not null and p_months not in (3, 6, 12) then raise exception 'كل 3 أو 6 أو 12 شهرا'; end if;
  insert into public.it_settings(company_id, review_every_months, review_days) values (p_company, p_months, coalesce(p_days, 14))
  on conflict (company_id) do update set review_every_months = excluded.review_every_months, review_days = excluded.review_days, updated_at = now();
end $$;
revoke all on function public.it_review_schedule_set(uuid, int, int) from public, anon;
grant execute on function public.it_review_schedule_set(uuid, int, int) to authenticated;

-- server job (daily): companies with a schedule whose last campaign is older than the interval get a new one, started in the
-- name of the company's IT owner (the person the reviews fall back to)
create or replace function public.it_reviews_auto() returns int
language plpgsql volatile security definer set search_path = public as $$
declare s record; n int := 0; who uuid; last date;
begin
  for s in select x.* from public.it_settings x where x.review_every_months is not null and public.tier_ok(x.company_id, 'numow') loop
    select max(r.created_at)::date into last from public.it_reviews r where r.company_id = s.company_id;
    if last is not null and last > public.riyadh_today() - make_interval(months => s.review_every_months) then continue; end if;
    who := public.it_owner(s.company_id);
    if who is null then continue; end if;
    perform set_config('request.jwt.claim.sub', who::text, true);
    perform set_config('request.jwt.claims', '{"aal":"aal2"}', true);
    begin
      perform public.it_review_start(s.company_id, 'مراجعة الصلاحيات الدورية ' || to_char(public.riyadh_today(), 'YYYY-MM'), public.riyadh_today() + s.review_days, null, true);
      update public.it_settings set review_last_auto = public.riyadh_today() where company_id = s.company_id;
      n := n + 1;
    exception when others then null;   -- a company that cannot start one (no IT owner left, plan changed) is skipped quietly
    end;
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '', true);
  end loop;
  return n;
end $$;
revoke all on function public.it_reviews_auto() from public, anon, authenticated;
-- reminders: a reviewer with undecided items three days before the due date, and every day once it is late
create or replace function public.it_review_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language sql stable security definer set search_path = public as $$
  select i.reviewer_user, 'itrev:' || r.id || ':' || case when r.due_on < public.riyadh_today() then public.riyadh_today()::text else 'soon' end,
         case when r.due_on < public.riyadh_today() then 'تأخرت مراجعة الصلاحيات' else 'مراجعة صلاحيات بانتظارك' end,
         r.title || ' — ' || count(*) || ' بند — ' || r.due_on, '#/it?tab=reviews'
    from public.it_review_items i join public.it_reviews r on r.id = i.review_id
   where r.status = 'open' and i.decision is null and i.reviewer_user is not null and r.due_on <= public.riyadh_today() + 3
     and exists(select 1 from public.push_subscriptions s where s.user_id = i.reviewer_user)
   group by i.reviewer_user, r.id, r.title, r.due_on
  having not exists(select 1 from public.push_sent x where x.user_id = i.reviewer_user
                     and x.key = 'itrev:' || r.id || ':' || case when r.due_on < public.riyadh_today() then public.riyadh_today()::text else 'soon' end)
$$;
revoke all on function public.it_review_push_due() from public, anon, authenticated;

-- 17b. segregation of duties that blocks: a rule marked «prevent» refuses giving a person the second of two conflicting accesses
-- (in the systems register and in Waad's own roles and permissions); other rules keep only reporting
alter table public.it_sod_rules add column if not exists prevent boolean not null default false;
create or replace function public.it_sod_violations(p_company uuid, p_emp uuid) returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(distinct r.title), '{}') from public.it_sod_rules r
    join lateral (select * from public.it_access_all(p_company) a where a.employee_id = p_emp) x on x.system_id = r.a_system and (r.a_level is null or x.level = r.a_level)
    join lateral (select * from public.it_access_all(p_company) a where a.employee_id = p_emp) y on y.system_id = r.b_system and (r.b_level is null or y.level = r.b_level)
         and (x.system_id <> y.system_id or x.level <> y.level)
   where r.company_id = p_company and r.prevent
$$;
revoke all on function public.it_sod_violations(uuid, uuid) from public, anon, authenticated;
create or replace function public.it_sod_block() returns trigger language plpgsql security definer set search_path = public as $$
declare emp uuid; v text[]; n jsonb := to_jsonb(new);
begin
  if not exists(select 1 from public.it_sod_rules r where r.company_id = new.company_id and r.prevent) then return null; end if;
  emp := case when tg_table_name in ('it_access', 'members') then nullif(n->>'employee_id', '')::uuid
              else (select m.employee_id from public.members m where m.company_id = new.company_id and m.user_id = (n->>'user_id')::uuid) end;
  if emp is null then return null; end if;
  v := public.it_sod_violations(new.company_id, emp);
  if cardinality(v) > 0 then raise exception 'فصل المهام: لا يجمع شخص واحد بين صلاحيتين متعارضتين (%)', array_to_string(v, '، ') using errcode = '42501'; end if;
  return null;
end $$;
revoke all on function public.it_sod_block() from public, anon, authenticated;
drop trigger if exists it_sod_block on public.it_access;
create trigger it_sod_block after insert or update on public.it_access for each row when (new.revoked_on is null) execute function public.it_sod_block();
drop trigger if exists it_sod_block on public.member_perms;
create trigger it_sod_block after insert or update on public.member_perms for each row execute function public.it_sod_block();
drop trigger if exists it_sod_block on public.members;
create trigger it_sod_block after insert or update of role, extra_roles, employee_id on public.members for each row execute function public.it_sod_block();

-- 17c. phishing drills inside Waad: a realistic-looking notice reaches the chosen staff in their bell; opening its link is
-- recorded as a click and shows a short lesson, «report as suspicious» is recorded as the right answer. Nothing leaves Waad.
create table if not exists public.phish_campaigns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 120),
  lure text not null check (length(btrim(lure)) between 5 and 200),
  lesson text check (lesson is null or length(lesson) <= 2000),
  department_id uuid references public.departments(id) on delete set null,
  status text not null default 'open' check (status in ('open','closed')),
  by_name text, created_at timestamptz not null default now(), closes_on date not null,
  unique (company_id, no)
);
create index if not exists phish_campaigns_co on public.phish_campaigns(company_id, created_at desc);
create index if not exists phish_campaigns_dept on public.phish_campaigns(department_id);
create table if not exists public.phish_targets (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.phish_campaigns(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  token uuid not null unique default gen_random_uuid(),
  clicked_at timestamptz, reported_at timestamptz,
  unique (campaign_id, user_id)
);
create index if not exists phish_targets_user on public.phish_targets(user_id) where clicked_at is null and reported_at is null;
create index if not exists phish_targets_co on public.phish_targets(company_id);
create index if not exists phish_targets_emp on public.phish_targets(employee_id);
alter table public.phish_campaigns enable row level security;
alter table public.phish_targets enable row level security;
drop policy if exists phc_read on public.phish_campaigns;
create policy phc_read on public.phish_campaigns for select using (company_id in (select public.it_cos()));
revoke all on public.phish_campaigns, public.phish_targets from anon;
revoke insert, update, delete on public.phish_campaigns, public.phish_targets from authenticated;
grant select on public.phish_campaigns to authenticated;
drop trigger if exists a0_ro_guard on public.phish_campaigns;
create trigger a0_ro_guard before insert or update or delete on public.phish_campaigns for each row execute function public.ro_guard();
drop trigger if exists a0_ro_guard on public.phish_targets;
create trigger a0_ro_guard before insert or update or delete on public.phish_targets for each row execute function public.ro_guard();

create or replace function public.phish_start(p_company uuid, p_title text, p_lure text, p_lesson text, p_dept uuid, p_days int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare cid uuid; n int;
begin
  perform public.it_need(p_company);
  if coalesce(p_days, 7) not between 1 and 30 then raise exception 'مدة الحملة من يوم إلى 30 يوما'; end if;
  if p_dept is not null and not exists(select 1 from public.departments d where d.id = p_dept and d.company_id = p_company) then raise exception 'القسم ليس في منشأتك'; end if;
  insert into public.phish_campaigns(company_id, no, title, lure, lesson, department_id, by_name, closes_on)
  values (p_company, public.next_doc_no(p_company, 'PH'), btrim(p_title), btrim(p_lure), nullif(btrim(coalesce(p_lesson, '')), ''), p_dept, public.signer_name(p_company), public.riyadh_today() + coalesce(p_days, 7))
  returning id into cid;
  insert into public.phish_targets(campaign_id, company_id, employee_id, user_id)
  select cid, p_company, m.employee_id, m.user_id from public.members m join public.employees e on e.id = m.employee_id
   where m.company_id = p_company and m.user_id <> (select auth.uid()) and (e.end_date is null or e.end_date >= public.riyadh_today())
     and (p_dept is null or e.department_id = p_dept)
     and not exists(select 1 from public.it_team t where t.company_id = p_company and t.user_id = m.user_id);
  get diagnostics n = row_count;
  return jsonb_build_object('id', cid, 'targets', n);
end $$;
create or replace function public.phish_close(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.phish_campaigns;
begin
  select * into c from public.phish_campaigns where id = p_id;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(c.company_id);
  update public.phish_campaigns set status = 'closed' where id = p_id;
end $$;
-- what reaches my bell: the lure text only, while the campaign is open and I have not acted
create or replace function public.phish_mine(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('token', t.token, 'lure', c.lure, 'at', c.created_at) order by c.created_at), '[]')
    from public.phish_targets t join public.phish_campaigns c on c.id = t.campaign_id
   where t.user_id = (select auth.uid()) and t.company_id = p_company and c.status = 'open' and c.closes_on >= public.riyadh_today()
     and t.clicked_at is null and t.reported_at is null
$$;
-- opened (p_report false) or reported as suspicious (true); returns the lesson
create or replace function public.phish_act(p_token uuid, p_report boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.phish_targets; c public.phish_campaigns;
begin
  select * into t from public.phish_targets where token = p_token and user_id = (select auth.uid());
  if not found then raise exception 'غير موجود'; end if;
  select * into c from public.phish_campaigns where id = t.campaign_id;
  if p_report then update public.phish_targets set reported_at = coalesce(reported_at, now()) where id = t.id;
  else update public.phish_targets set clicked_at = coalesce(clicked_at, now()) where id = t.id; end if;
  return jsonb_build_object('reported', p_report, 'lesson', c.lesson, 'title', c.title);
end $$;
create or replace function public.phish_results(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'title', c.title, 'lure', c.lure, 'status', c.status, 'created_at', c.created_at, 'closes_on', c.closes_on,
      'dept', (select d.name from public.departments d where d.id = c.department_id),
      'targets', (select count(*) from public.phish_targets t where t.campaign_id = c.id),
      'clicked', (select count(*) from public.phish_targets t where t.campaign_id = c.id and t.clicked_at is not null),
      'reported', (select count(*) from public.phish_targets t where t.campaign_id = c.id and t.reported_at is not null),
      'people', (select coalesce(jsonb_agg(jsonb_build_object('name', e.full_name, 'clicked', t.clicked_at, 'reported', t.reported_at) order by e.full_name), '[]')
                   from public.phish_targets t left join public.employees e on e.id = t.employee_id where t.campaign_id = c.id
                    and (t.employee_id is null or p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, t.employee_id)))) order by c.created_at desc)
    from public.phish_campaigns c where c.company_id = p_company), '[]');
end $$;
revoke all on function public.phish_start(uuid, text, text, text, uuid, int), public.phish_close(uuid), public.phish_mine(uuid), public.phish_act(uuid, boolean), public.phish_results(uuid) from public, anon;
grant execute on function public.phish_start(uuid, text, text, text, uuid, int), public.phish_close(uuid), public.phish_mine(uuid), public.phish_act(uuid, boolean), public.phish_results(uuid) to authenticated;

-- 17d. a change or a ticket belongs to a project (the IT projects run in the projects section)
alter table public.it_changes add column if not exists project_id uuid references public.projects(id) on delete set null;
alter table public.it_tickets add column if not exists project_id uuid references public.projects(id) on delete set null;
create index if not exists it_changes_project on public.it_changes(project_id);
create index if not exists it_tickets_project on public.it_tickets(project_id);
create or replace function public.it_project_link(p_kind text, p_id uuid, p_project uuid) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if p_kind = 'change' then select company_id into cid from public.it_changes where id = p_id;
  elsif p_kind = 'ticket' then select company_id into cid from public.it_tickets where id = p_id;
  else raise exception 'نوع غير معروف'; end if;
  if cid is null then raise exception 'غير موجود'; end if;
  perform public.it_need(cid);
  if p_project is not null and not exists(select 1 from public.projects p where p.id = p_project and p.company_id = cid) then raise exception 'المشروع ليس في منشأتك'; end if;
  if p_kind = 'change' then update public.it_changes set project_id = p_project where id = p_id;
  else update public.it_tickets set project_id = p_project where id = p_id; end if;
end $$;
-- the project's page lists its IT changes and tickets
create or replace function public.project_it_items(p_project uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cid uuid;
begin
  select company_id into cid from public.projects where id = p_project;
  if cid is null or not (cid in (select public.it_cos()) or public.fin_can(cid, 'proj')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'changes', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'title', c.title, 'status', c.status, 'starts_at', c.starts_at) order by c.created_at desc) from public.it_changes c where c.project_id = p_project), '[]'),
    'tickets', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'no', t.no, 'subject', t.subject, 'status', t.status) order by t.created_at desc) from public.it_tickets t where t.project_id = p_project), '[]'));
end $$;
revoke all on function public.it_project_link(text, uuid, uuid), public.project_it_items(uuid) from public, anon;
grant execute on function public.it_project_link(text, uuid, uuid), public.project_it_items(uuid) to authenticated;

notify pgrst, 'reload schema';
