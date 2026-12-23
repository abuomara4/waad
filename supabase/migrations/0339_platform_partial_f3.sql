-- 0339 — shared platform items rated «ناقصة» (batch f3, 2026-12-23): the missing parts that are free.
-- Sections:
--   1. scheduled jobs on time: pg_cron inside the database when the extension exists (Supabase has it), the database's own
--      housekeeping every 5 minutes, and a «kick» that starts the notify workflow at once (GitHub's own timer is often late)
--      when something is due — needs pg_net and a GitHub token with Actions write on the repository, set by the Waad team
--   2. webhooks: retry with growing waits (1 min … 6 h), the last error kept, a delivery log, resend and a test message
--   3. password policy: a built-in list of leaked / common passwords and the person's own name or e-mail refused; temporary
--      lock of a management account after N failed sign-ins in a window (company setting), unlocked by time or by the owner
--   4. company mailbox (0332) for internal e-mails too: financial approval alerts by e-mail (only from the company's own tested
--      mailbox), and the notify job sends reports / reminders from it when it has one
--   5. the print designer: the parts of the letterhead in the company's order (print_prefs.layout)
--   6. paper contracts: whether the data-processing annex (DPA) was signed with the contract
--   7. status page: the service figures the Waad team announces (uptime target, first reply, restore time, data loss window)
--      shown only once set (owner's decision; nothing is announced by default)

/* a function's text changed in place (as 0336's c24_patch, which 0336 dropped): pairs of (old, new); a re-run is a no-op */
create or replace function public.f3_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i + 1] in src) > 0 then i := i + 2; continue; end if;
    if position(p_pairs[i] in src) = 0 then raise exception '0339: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.f3_patch(regprocedure, text[]) from public, anon, authenticated;

/* ================= 1. scheduled jobs inside the database ================= */
-- the kick: the notify workflow (.github/workflows/notify.yml) started through GitHub's workflow_dispatch the moment something is due;
-- its 10-minute timer stays as the fallback. The token sits in a table with no grants (like company_mail_out_secrets).
create table if not exists public.job_kick (
  id boolean primary key default true check (id),
  repo text check (repo is null or repo ~ '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'),
  workflow text not null default 'notify.yml' check (workflow ~ '^[a-z0-9_.-]+\.ya?ml$'),
  on_ boolean not null default false,
  last_kick_at timestamptz, kicks int not null default 0, last_tick_at timestamptz, ticks int not null default 0,
  updated_by uuid, updated_at timestamptz
);
insert into public.job_kick(id) values (true) on conflict do nothing;
create table if not exists public.job_kick_secret (
  id boolean primary key default true check (id),
  token text not null check (length(token) between 20 and 300)
);
alter table public.job_kick enable row level security;
alter table public.job_kick_secret enable row level security;
revoke all on public.job_kick, public.job_kick_secret from public, anon, authenticated;

-- is there anything the notify workflow should send now? (cheap checks only)
create or replace function public.job_work_due() returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  if exists(select 1 from public.webhook_deliveries d where d.delivered_at is null and d.attempts < 6 and coalesce(d.next_at, d.created_at) <= now()) then return true; end if;
  if exists(select 1 from public.mail_outbox o where o.status = 'queued') then return true; end if;
  if exists(select 1 from public.reports_due() limit 1) then return true; end if;
  return false;
exception when undefined_column or undefined_table or undefined_function then return false;
end $$;
revoke all on function public.job_work_due() from public, anon, authenticated;

-- every 5 minutes (pg_cron): the database's own jobs (no e-mail, no outside call), then the kick when work is waiting
create or replace function public.cron_tick() returns jsonb
language plpgsql security definer set search_path = public as $$
declare k public.job_kick; tok text; out jsonb := '{}'; n int;
begin
  begin n := public.idle_sessions_end(); out := out || jsonb_build_object('idle', n); exception when others then out := out || '{"idle":"error"}'; end;
  begin n := public.doc_shares_sweep(); out := out || jsonb_build_object('shares', n); exception when others then out := out || '{"shares":"error"}'; end;
  update public.job_kick set last_tick_at = now(), ticks = ticks + 1 where id returning * into k;
  if k.on_ and k.repo is not null and (k.last_kick_at is null or k.last_kick_at < now() - interval '9 minutes')
     and exists(select 1 from pg_extension where extname = 'pg_net') and public.job_work_due() then
    select s.token into tok from public.job_kick_secret s where s.id;
    if tok is not null then
      begin
        execute 'select net.http_post(url := $1, body := $2, headers := $3)'
          using 'https://api.github.com/repos/' || k.repo || '/actions/workflows/' || k.workflow || '/dispatches',
                jsonb_build_object('ref', 'main'),
                jsonb_build_object('Authorization', 'Bearer ' || tok, 'Accept', 'application/vnd.github+json', 'User-Agent', 'Waad-jobs', 'X-GitHub-Api-Version', '2022-11-28');
        update public.job_kick set last_kick_at = now(), kicks = kicks + 1 where id;
        out := out || '{"kick":true}';
      exception when others then out := out || '{"kick":"error"}';
      end;
    end if;
  end if;
  return out;
end $$;
revoke all on function public.cron_tick() from public, anon, authenticated;

-- install the schedule when the database has pg_cron (Supabase does; the tests' plain Postgres does not, and then nothing happens)
do $$
begin
  if exists(select 1 from pg_available_extensions where name = 'pg_net') then
    begin
      execute 'create extension if not exists pg_net with schema extensions';
      -- outside calls only from Waad's own definer functions (cron_tick), never by a signed-in user
      execute 'revoke all on all functions in schema net from public, anon, authenticated';
      -- its queue keeps the request headers (the GitHub token) until sent: never readable by a signed-in user or anon
      execute 'revoke all on all tables in schema net from public, anon, authenticated';
    exception when others then raise notice '0339: pg_net not enabled (%)', sqlerrm; end;
  end if;
  if exists(select 1 from pg_available_extensions where name = 'pg_cron') then
    begin
      execute 'create extension if not exists pg_cron';
      execute $q$select cron.schedule('waad-tick', '*/5 * * * *', 'select public.cron_tick()')$q$;
    exception when others then raise notice '0339: pg_cron not enabled (%)', sqlerrm;
    end;
  end if;
end $$;

-- the Waad team's admin site: state and settings (perm «settings»)
create or replace function public.platform_jobs_state() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare k public.job_kick;
begin
  perform public.platform_need('settings');
  select * into k from public.job_kick where id;
  return jsonb_build_object('cron', exists(select 1 from pg_extension where extname = 'pg_cron'), 'net', exists(select 1 from pg_extension where extname = 'pg_net'),
    'repo', k.repo, 'workflow', k.workflow, 'on', k.on_, 'token', exists(select 1 from public.job_kick_secret where id),
    'last_tick_at', k.last_tick_at, 'ticks', k.ticks, 'last_kick_at', k.last_kick_at, 'kicks', k.kicks);
end $$;
create or replace function public.platform_jobs_set(p_on boolean, p_repo text, p_token text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('settings');
  perform public.platform_guard();
  if p_repo is not null and btrim(p_repo) !~ '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' then raise exception 'اكتب المستودع بالشكل owner/repo'; end if;
  if coalesce(p_token, '') <> '' and length(btrim(p_token)) not between 20 and 300 then raise exception 'الرمز غير صحيح'; end if;
  if coalesce(p_on, false) and coalesce(p_token, '') = '' and not exists(select 1 from public.job_kick_secret where id) then raise exception 'أضف رمز GitHub أولا'; end if;
  update public.job_kick set on_ = coalesce(p_on, false), repo = coalesce(nullif(btrim(p_repo), ''), repo), updated_by = auth.uid(), updated_at = now() where id;
  if p_token = '' then delete from public.job_kick_secret where id;   -- an empty token removes the stored one
  elsif p_token is not null then
    insert into public.job_kick_secret(id, token) values (true, btrim(p_token)) on conflict (id) do update set token = excluded.token;
  end if;
end $$;
revoke all on function public.platform_jobs_state(), public.platform_jobs_set(boolean, text, text) from public, anon;
grant execute on function public.platform_jobs_state(), public.platform_jobs_set(boolean, text, text) to authenticated;

/* ================= 2. webhooks: retry with growing waits, the delivery log, resend, a test ================= */
alter table public.webhook_deliveries add column if not exists next_at timestamptz;
alter table public.webhook_deliveries add column if not exists last_error text check (last_error is null or length(last_error) <= 200);
alter table public.webhook_deliveries add column if not exists last_at timestamptz;
create index if not exists webhook_deliveries_next on public.webhook_deliveries(next_at) where delivered_at is null;
-- pure rule (tested): the wait before try number n+1 after n failed tries — 1 min, 5 min, 30 min, 2 h, 6 h; the sixth failure stops
create or replace function public.wh_backoff(p_tries int) returns interval
language sql immutable set search_path = public as $$
  select case greatest(coalesce(p_tries, 0), 0) when 0 then interval '0' when 1 then interval '1 minute' when 2 then interval '5 minutes'
              when 3 then interval '30 minutes' when 4 then interval '2 hours' else interval '6 hours' end
$$;
revoke all on function public.wh_backoff(int) from public, anon;
grant execute on function public.wh_backoff(int) to authenticated;
create or replace function public.webhooks_due() returns table(id bigint, url text, secret text, event text, payload jsonb)
language sql stable security definer set search_path = public as $$
  select d.id, w.url, w.secret, d.event, d.payload from public.webhook_deliveries d join public.webhook_endpoints w on w.id = d.endpoint_id
   where d.delivered_at is null and d.attempts < 6 and w.active and coalesce(d.next_at, d.created_at) <= now() order by d.id limit 300
$$;
revoke all on function public.webhooks_due() from public, anon, authenticated;
-- the old three-argument mark stays for a notify job not yet updated; the new one keeps the reason (status 0 = no answer)
create or replace function public.webhook_mark(p_id bigint, p_status int, p_ok boolean, p_error text) returns void
language plpgsql security definer set search_path = public as $$
declare e uuid; n int;
begin
  update public.webhook_deliveries set attempts = attempts + 1, last_status = p_status, last_at = now(),
         delivered_at = case when p_ok then now() end,
         last_error = case when p_ok then null else left(coalesce(nullif(btrim(p_error), ''), case when coalesce(p_status, 0) = 0 then 'no answer' else 'HTTP ' || p_status end), 200) end
   where id = p_id returning endpoint_id, attempts into e, n;
  if e is null then return; end if;
  if not p_ok then update public.webhook_deliveries set next_at = now() + public.wh_backoff(n) where id = p_id; end if;
  update public.webhook_endpoints set last_status = p_status, last_at = now(), failures = case when p_ok then 0 else failures + 1 end,
    active = case when not p_ok and failures + 1 >= 50 then false else active end where id = e;
  delete from public.webhook_deliveries where delivered_at < now() - interval '30 days';
end $$;
create or replace function public.webhook_mark(p_id bigint, p_status int, p_ok boolean) returns void
language sql security definer set search_path = public as $$ select public.webhook_mark(p_id, p_status, p_ok, null) $$;
revoke all on function public.webhook_mark(bigint, int, boolean, text), public.webhook_mark(bigint, int, boolean) from public, anon, authenticated;

-- the company's log for one endpoint: the last 100 deliveries (the payload stays on the server)
create or replace function public.webhook_log(p_company uuid, p_endpoint uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.webhook_endpoints w where w.id = p_endpoint and w.company_id = p_company) then raise exception 'الرابط غير موجود'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'event', d.event, 'created_at', d.created_at, 'attempts', d.attempts, 'status', d.last_status,
      'error', d.last_error, 'last_at', d.last_at, 'delivered_at', d.delivered_at,
      'next_at', case when d.delivered_at is null and d.attempts < 6 then coalesce(d.next_at, d.created_at) end,
      'state', case when d.delivered_at is not null then 'ok' when d.attempts >= 6 then 'failed' when d.attempts > 0 then 'retry' else 'queued' end) order by d.id desc)
    from (select * from public.webhook_deliveries x where x.endpoint_id = p_endpoint order by x.id desc limit 100) d), '[]');
end $$;
-- send again: a stopped delivery (six failures) or one waiting for its next try goes out on the next run
create or replace function public.webhook_redeliver(p_company uuid, p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  update public.webhook_deliveries set attempts = 0, next_at = now(), last_error = null
   where id = p_id and company_id = p_company and delivered_at is null;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'الرسالة غير موجودة أو وصلت من قبل'; end if;
  update public.webhook_endpoints w set active = true, failures = 0 from public.webhook_deliveries d where d.id = p_id and w.id = d.endpoint_id and not w.active;
end $$;
-- a test message («ping») to check the receiving system and its signature check
create or replace function public.webhook_test(p_company uuid, p_endpoint uuid) returns bigint
language plpgsql security definer set search_path = public as $$
declare v bigint;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.webhook_endpoints w where w.id = p_endpoint and w.company_id = p_company) then raise exception 'الرابط غير موجود'; end if;
  if (select count(*) from public.webhook_deliveries where endpoint_id = p_endpoint and event = 'ping' and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'رسائل تجربة كثيرة في ساعة واحدة'; end if;
  insert into public.webhook_deliveries(endpoint_id, company_id, event, payload, next_at)
  values (p_endpoint, p_company, 'ping', jsonb_build_object('event', 'ping', 'at', now(), 'company_id', p_company, 'note', 'Waad test message'), now())
  returning id into v;
  return v;
end $$;
revoke all on function public.webhook_log(uuid, uuid), public.webhook_redeliver(uuid, bigint), public.webhook_test(uuid, uuid) from public, anon;
grant execute on function public.webhook_log(uuid, uuid), public.webhook_redeliver(uuid, bigint), public.webhook_test(uuid, uuid) to authenticated;

/* ================= 3. password policy: leaked / common passwords, the person's own name; lock after failed sign-ins ================= */
-- A built-in list of the passwords found most often in public leak lists, kept inside Waad (no outside service: the password never
-- leaves the database). Compared in lower case, and also with the trailing digits / symbols stripped («Password2024!» → «password»).
create table if not exists public.pw_common (pw text primary key);
alter table public.pw_common enable row level security;
revoke all on public.pw_common from public, anon, authenticated;
insert into public.pw_common(pw) select unnest(array[
  '123456','123456789','12345678','password','qwerty','qwerty123','1q2w3e4r','12345','1234567','111111','1234567890','123123','abc123','000000','iloveyou',
  'password1','password123','qwertyuiop','123321','654321','666666','121212','7777777','987654321','1qaz2wsx','zaq12wsx','qazwsx','asdfghjkl','asdf1234',
  'aa123456','a123456','a1234567','a12345678','abcd1234','abcdef','abcdefg','abc12345','admin','admin123','admin1234','administrator','root','toor',
  'welcome','welcome1','welcome123','letmein','monkey','dragon','master','sunshine','princess','football','baseball','superman','batman','shadow',
  'michael','jennifer','charlie','trustno1','whatever','freedom','hello','hello123','login','passw0rd','p@ssw0rd','p@ssword','pa$$word','changeme',
  'secret','test','test123','test1234','guest','user','default','qwe123','qweasd','qweasdzxc','zxcvbnm','zxcvbn','q1w2e3r4','q1w2e3r4t5','1qazxsw2',
  'iloveu','loveyou','love123','mustang','access','starwars','computer','internet','samsung','apple','google','microsoft','iphone','android',
  'saudi','saudia','ksa','riyadh','jeddah','makkah','mecca','madinah','dammam','alriyadh','saudiarabia','alhilal','alnassr','hilal','nassr','ittihad','ahli',
  'mohammed','muhammad','mohamed','ahmed','abdullah','abdulaziz','khalid','faisal','fahad','salman','sultan','omar','ali','sara','fatima','noura',
  'allah','bismillah','alhamdulillah','mashallah','inshallah','subhanallah','islam','muslim','habibi','habibti',
  'waad','company','office','work','manager','employee','finance','account','accounts','hr','payroll',
  '11223344','112233','12341234','121314','159753','147258369','147258','258369','369258','741852963','987654','11111111','00000000','88888888',
  '99999999','12121212','55555555','22222222','123qwe','qwe123qwe','1234qwer','qwer1234','asd123','asd12345','zxc123','abc123456','a1b2c3d4','a1b2c3'
]) on conflict do nothing;

-- pure rule (tested): a password that is a common one, the person's own e-mail name or the company's name. Empty = acceptable.
create or replace function public.pw_weak(p_pw text, p_email text, p_names text[]) returns text
language plpgsql immutable set search_path = public as $$
declare low text := lower(coalesce(p_pw, '')); who text := lower(split_part(coalesce(p_email, ''), '@', 1)); n text;
begin
  if length(who) >= 4 and position(who in low) > 0 then return 'كلمة المرور تحتوي اسم بريدك، اختر غيرها'; end if;
  foreach n in array coalesce(p_names, '{}') loop
    n := lower(regexp_replace(coalesce(n, ''), '\s+', '', 'g'));
    if length(n) >= 4 and position(n in regexp_replace(low, '\s+', '', 'g')) > 0 then return 'كلمة المرور تحتوي اسم المنشأة، اختر غيرها'; end if;
  end loop;
  return '';
end $$;
revoke all on function public.pw_weak(text, text, text[]) from public, anon;
grant execute on function public.pw_weak(text, text, text[]) to authenticated;
-- is it (or its letters without the digits/symbols at its end) on the leaked-passwords list?
create or replace function public.pw_leaked(p_pw text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.pw_common c where c.pw = lower(coalesce(p_pw, ''))
                   or (length(c.pw) >= 4 and c.pw = regexp_replace(lower(coalesce(p_pw, '')), '[0-9!@#$%^&*._-]+$', ''))
                   or (length(c.pw) >= 4 and c.pw = regexp_replace(regexp_replace(lower(coalesce(p_pw, '')), '[0-9!@#$%^&*._-]+$', ''), '^[0-9!@#$%^&*._-]+', '')))
$$;
revoke all on function public.pw_leaked(text) from public, anon, authenticated;

create or replace function public.pw_accept(p_pw text) returns void
language plpgsql stable security definer set search_path = public, extensions as $$
declare pol jsonb := public.pw_policy_me(); e text; em text; names text[];
begin
  if (select auth.uid()) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  e := public.pw_problem(p_pw, (pol->>'min')::int, (pol->>'complex')::boolean);
  if e <> '' then raise exception '%', e; end if;
  if public.pw_leaked(p_pw) then raise exception 'كلمة المرور هذه في قوائم كلمات المرور المسربة أو الشائعة، اختر غيرها'; end if;
  select u.email into em from auth.users u where u.id = (select auth.uid());
  select array_agg(c.name) into names from public.members m join public.companies c on c.id = m.company_id where m.user_id = (select auth.uid());
  e := public.pw_weak(p_pw, case when lower(coalesce(em, '')) like '%@staff.waad.app' then null else em end, names);
  if e <> '' then raise exception '%', e; end if;
  if (pol->>'history')::int > 0 and exists(select 1 from (select h.hash from public.password_history h where h.user_id = (select auth.uid()) order by h.at desc limit (pol->>'history')::int) x
                                            where x.hash = crypt(p_pw, x.hash)) then
    raise exception 'استخدمت كلمة المرور هذه من قبل، اختر غيرها'; end if;
end $$;
revoke all on function public.pw_accept(text) from public, anon;
grant execute on function public.pw_accept(text) to authenticated;

-- Lock: a company may lock a management account (any role beyond «employee»; never the owner) for M minutes after N failed
-- sign-ins inside those M minutes. The sign-in service (GoTrue) still accepts the right password, but while locked aal_ok() is false,
-- so the account sees no company data — like the e-mail-domain (0303) and IP (0332) rules. The owner or the system admin can unlock.
-- Failed attempts are those recorded by login_fail_note (0332; at most 20 an hour per account, 30 per address).
alter table public.companies add column if not exists lock_after int check (lock_after is null or lock_after between 3 and 20);
alter table public.companies add column if not exists lock_minutes int not null default 15 check (lock_minutes between 5 and 1440);
create table if not exists public.acct_unlocks (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  at timestamptz not null default now(),
  by_user uuid default auth.uid()
);
create index if not exists acct_unlocks_user on public.acct_unlocks(user_id, at desc);
create index if not exists acct_unlocks_company on public.acct_unlocks(company_id);
alter table public.acct_unlocks enable row level security;
revoke all on public.acct_unlocks from public, anon, authenticated;
-- a read-only company (0294) writes nothing new: the lock still ends by itself after lock_minutes
drop trigger if exists a0_ro_guard on public.acct_unlocks;
create trigger a0_ro_guard before insert or update or delete on public.acct_unlocks for each row execute function public.ro_guard();

-- pure rule (tested): locked when the failures since max(window start, last unlock) reach the limit
create or replace function public.lock_hit(p_fails int, p_after int) returns boolean
language sql immutable set search_path = public as $$ select coalesce(p_after, 0) >= 3 and coalesce(p_fails, 0) >= p_after $$;
revoke all on function public.lock_hit(int, int) from public, anon;
grant execute on function public.lock_hit(int, int) to authenticated;

-- the person's lock for one company row (null = not locked): until when
create or replace function public.lock_until(p_user uuid, p_company uuid) returns timestamptz
language sql stable security definer set search_path = public as $$
  select case when public.lock_hit(count(*)::int, c.lock_after) then max(l.at) + make_interval(mins => c.lock_minutes) end
    from public.companies c
    join public.login_events l on l.user_id = p_user and not l.ok
         and l.at > greatest(now() - make_interval(mins => c.lock_minutes),
                             coalesce((select max(u.at) from public.acct_unlocks u where u.user_id = p_user and u.company_id = c.id), '-infinity'))
   where c.id = p_company and c.lock_after is not null
   group by c.lock_after, c.lock_minutes
$$;
revoke all on function public.lock_until(uuid, uuid) from public, anon, authenticated;

create or replace function public.acct_lock_me() returns boolean
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); k text; c text; r boolean;
begin
  if u is null then return false; end if;
  k := u::text || '|' || statement_timestamp()::text || '=';
  c := current_setting('waad.lockblk', true);
  if c is not null and left(c, length(k)) = k then return substr(c, length(k) + 1) = 't'; end if;
  r := exists(select 1 from public.members m join public.companies co on co.id = m.company_id
               where m.user_id = u and co.lock_after is not null and m.role <> 'owner'
                 and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0)
                 and public.lock_until(u, co.id) > now());
  perform set_config('waad.lockblk', k || case when r then 't' else 'f' end, true);
  return r;
end $$;
revoke all on function public.acct_lock_me() from public, anon, authenticated;

create or replace function public.aal_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select (coalesce(auth.jwt()->>'aal', 'aal1') = 'aal2'
      or (not exists(select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') and not public.mfa_required_me()))
     and not public.domain_block_me() and not public.ip_block_me() and not public.acct_lock_me()
$$;

-- the app: why it shows nothing (no aal_ok inside, so it answers)
create or replace function public.lock_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('locked', coalesce(bool_or(public.lock_until((select auth.uid()), m.company_id) > now()), false),
                            'until', max(public.lock_until((select auth.uid()), m.company_id)))
    from public.members m join public.companies co on co.id = m.company_id
   where m.user_id = (select auth.uid()) and co.lock_after is not null and m.role <> 'owner'
     and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0)
$$;
create or replace function public.lock_policy_set(p_company uuid, p_after int, p_minutes int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if p_after is not null and p_after not between 3 and 20 then raise exception 'عدد المحاولات من 3 إلى 20'; end if;
  if coalesce(p_minutes, 15) not between 5 and 1440 then raise exception 'مدة القفل من 5 دقائق إلى 24 ساعة'; end if;
  update public.companies set lock_after = p_after, lock_minutes = coalesce(p_minutes, 15) where id = p_company;
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'lock',
    case when p_after is null then 'قفل الحساب بعد المحاولات الفاشلة: متوقف' else 'قفل الحساب بعد ' || p_after || ' محاولات فاشلة لمدة ' || coalesce(p_minutes, 15) || ' دقيقة' end);
end $$;
-- who is locked now in my company (owner / admin)
create or replace function public.company_locks(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'name', x.name, 'until', x.until) order by x.until desc)
    from (select m.user_id, coalesce(e.full_name, u.email) as name, public.lock_until(m.user_id, p_company) as until
            from public.members m join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id
           where m.company_id = p_company and m.role <> 'owner' and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0)) x
   where x.until > now()), '[]');
end $$;
create or replace function public.acct_unlock(p_company uuid, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم غير موجود في المنشأة'; end if;
  insert into public.acct_unlocks(company_id, user_id) values (p_company, p_user);
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'unlock', 'فك قفل حساب');
end $$;
revoke all on function public.lock_state(), public.lock_policy_set(uuid, int, int), public.company_locks(uuid), public.acct_unlock(uuid, uuid) from public, anon;
grant execute on function public.lock_state(), public.lock_policy_set(uuid, int, int), public.company_locks(uuid), public.acct_unlock(uuid, uuid) to authenticated;

/* ================= 4. the company's own mailbox for internal e-mails: financial approval alerts ================= */
-- Owner's decision (2026-12-20): a company's e-mails leave from its own mailbox. Approval alerts by e-mail therefore go only for
-- companies with a tested mailbox (company_mail_out, 0332); without one the phone alert (0303) stays the only outside alert.
create table if not exists public.appr_mail_sent (
  user_id uuid not null references auth.users(id) on delete cascade,
  key text not null,
  at timestamptz not null default now(),
  primary key (user_id, key)
);
alter table public.appr_mail_sent enable row level security;
revoke all on public.appr_mail_sent from public, anon, authenticated;
create or replace function public.appr_mail_due() returns table(user_id uuid, company_id uuid, email text, name text, company text, keys text[], lines text[], late boolean)
language plpgsql security definer set search_path = public, auth as $$
declare u record;
begin
  for u in select distinct m.user_id, m.company_id, usr.email, c.name as company
             from public.members m join public.companies c on c.id = m.company_id join auth.users usr on usr.id = m.user_id
             join public.company_mail_out b on b.company_id = m.company_id and b.enabled and b.status = 'ok'
            where m.role <> 'employee' and usr.email is not null and lower(usr.email) not like '%@staff.waad.app'
              and exists(select 1 from public.appr_requests p where p.company_id = m.company_id and p.status = 'pending') loop
    perform set_config('request.jwt.claim.sub', u.user_id::text, true);
    perform set_config('request.jwt.claims', '{"aal":"aal2"}', true);   -- the job has no sign-in: judge the person's roles as when signed in
    return query
    select u.user_id, u.company_id, u.email::text, coalesce(public.signer_name(u.company_id), u.email::text), u.company::text,
           array_agg(x.k order by x.no), array_agg(x.line order by x.no), bool_or(x.late)
      from (select p.no, 'apprm:' || p.id || ':' || p.step || case when p.escalate_hours is not null and now() > p.step_at + make_interval(hours => p.escalate_hours) then ':x' else '' end as k,
                   p.no || ' — ' || public.appr_type_ar(p.doc_type) || ' — ' || to_char(p.amount, 'FM999,999,999,990.00') || ' ريال' || coalesce(' — ' || p.maker_name, '') as line,
                   (p.escalate_hours is not null and now() > p.step_at + make_interval(hours => p.escalate_hours)) as late
              from public.appr_requests p
             where p.company_id = u.company_id and p.status = 'pending' and p.step_at > now() - interval '30 days' and public.appr_can_act(p)) x
     where not exists(select 1 from public.appr_mail_sent s where s.user_id = u.user_id and s.key = x.k)
     group by 1, 2, 3, 4, 5
    having count(*) > 0;
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
end $$;
create or replace function public.appr_mail_mark(p_user uuid, p_keys text[]) returns void
language sql security definer set search_path = public as $$
  insert into public.appr_mail_sent(user_id, key) select p_user, k from unnest(coalesce(p_keys, '{}')) k on conflict do nothing;
  delete from public.appr_mail_sent where at < now() - interval '60 days';
$$;
revoke all on function public.appr_mail_due(), public.appr_mail_mark(uuid, text[]) from public, anon, authenticated;

/* ================= 5. the print designer: the letterhead's parts in the company's order ================= */
-- print_prefs.layout = [{k, on}] in the order chosen by drag and drop; k ∈ logo, name, ids, address, title, date, label.
-- Pure rule (tested in SQL and in app/tests/platf3_test.js): unknown parts dropped, every known part once, missing ones appended on.
create or replace function public.print_layout_clean(p jsonb) returns jsonb
language sql immutable set search_path = public as $$
  with known(k, o) as (values ('label', 1), ('logo', 2), ('name', 3), ('ids', 4), ('address', 5), ('title', 6), ('date', 7)),
  given as (select e->>'k' as k, min(n) as n, bool_and(coalesce((e->>'on')::boolean, true)) as on_
              from jsonb_array_elements(case when jsonb_typeof(p) = 'array' then p else '[]' end) with ordinality as a(e, n)
             where jsonb_typeof(e) = 'object' and e->>'k' in (select k from known) and (e->'on' is null or jsonb_typeof(e->'on') = 'boolean') group by 1)
  select case when p is null or jsonb_typeof(p) is distinct from 'array' then null else
    (select jsonb_agg(jsonb_build_object('k', k.k, 'on', coalesce(g.on_, true)) order by coalesce(g.n, 100 + k.o)) from known k left join given g on g.k = k.k) end
$$;
revoke all on function public.print_layout_clean(jsonb) from public, anon;
grant execute on function public.print_layout_clean(jsonb) to authenticated;
select public.f3_patch('public.print_prefs_set(uuid, jsonb)', array[
  '''wm'', case when jsonb_typeof(p->''wm'') = ''boolean'' then p->''wm'' end));',
  '''wm'', case when jsonb_typeof(p->''wm'') = ''boolean'' then p->''wm'' end,
    ''layout'', public.print_layout_clean(p->''layout''),
    ''align'', case when p->>''align'' in (''start'',''center'',''split'') then p->>''align'' end));']);

/* ================= 6. paper contracts: the data-processing annex ================= */
alter table public.platform_contracts add column if not exists dpa_signed boolean not null default false;
create or replace function public.platform_contract_dpa_set(p_id uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('subs');
  perform public.platform_guard();
  update public.platform_contracts set dpa_signed = coalesce(p_on, false), updated_by = auth.uid(), updated_at = now() where id = p_id;
  if not found then raise exception 'العقد غير موجود'; end if;
end $$;
revoke all on function public.platform_contract_dpa_set(uuid, boolean) from public, anon;
grant execute on function public.platform_contract_dpa_set(uuid, boolean) to authenticated;
select public.f3_patch('public.platform_contracts_of(uuid)', array['''note'', k.note', '''note'', k.note, ''dpa_signed'', k.dpa_signed']);

/* ================= 7. the public status page: the service figures, once the Waad team sets them ================= */
create table if not exists public.platform_sla (
  id boolean primary key default true check (id),
  uptime numeric(5,2) check (uptime is null or uptime between 90 and 100),
  reply_hours int check (reply_hours is null or reply_hours between 1 and 168),
  rto_hours int check (rto_hours is null or rto_hours between 1 and 720),
  rpo_hours int check (rpo_hours is null or rpo_hours between 1 and 168),
  notice_hours int check (notice_hours is null or notice_hours between 1 and 720),
  published boolean not null default false,
  updated_by uuid, updated_at timestamptz
);
insert into public.platform_sla(id) values (true) on conflict do nothing;
alter table public.platform_sla enable row level security;
revoke all on public.platform_sla from public, anon, authenticated;
-- anon (the status page): nothing until published
create or replace function public.status_sla() returns jsonb
language sql stable security definer set search_path = public as $$
  select case when s.published then jsonb_strip_nulls(jsonb_build_object('uptime', s.uptime, 'reply_hours', s.reply_hours, 'rto_hours', s.rto_hours,
           'rpo_hours', s.rpo_hours, 'notice_hours', s.notice_hours, 'updated_at', s.updated_at)) end
    from public.platform_sla s where s.id
$$;
revoke all on function public.status_sla() from public;
grant execute on function public.status_sla() to anon, authenticated;
create or replace function public.platform_sla_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('site');
  return (select to_jsonb(s) - 'id' - 'updated_by' from public.platform_sla s where s.id);
end $$;
create or replace function public.platform_sla_set(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('site');
  perform public.platform_guard();
  update public.platform_sla set uptime = nullif(p->>'uptime', '')::numeric, reply_hours = nullif(p->>'reply_hours', '')::int, rto_hours = nullif(p->>'rto_hours', '')::int,
         rpo_hours = nullif(p->>'rpo_hours', '')::int, notice_hours = nullif(p->>'notice_hours', '')::int,
         published = coalesce((p->>'published')::boolean, false), updated_by = auth.uid(), updated_at = now() where id;
  if coalesce((p->>'published')::boolean, false) and (select uptime is null and reply_hours is null and rto_hours is null and rpo_hours is null from public.platform_sla where id) then
    raise exception 'اكتب رقما واحدا على الأقل قبل النشر'; end if;
end $$;
revoke all on function public.platform_sla_get(), public.platform_sla_set(jsonb) from public, anon;
grant execute on function public.platform_sla_get(), public.platform_sla_set(jsonb) to authenticated;

drop function public.f3_patch(regprocedure, text[]);
