-- 0343 — production readiness, the free fixes the owner approved (2026-12-23, audit «فحص الجاهزية للإنتاج»):
--   1. server-side errors kept in a table the Waad team reads (no company data: function name, error code, ids only):
--      from the app (a failed call's code), from the Edge Functions (service key) and from the database's own jobs (cron_tick)
--   2. job heartbeats (the notify and backup workflows say when they ran) + the figures the uptime workflow alerts on
--      (a spike in browser or server errors, a job that did not run on time); each alert kind at most once per 6 hours
--   3. the kiosk's punch sent again after the connection came back is recorded once (an idempotency key per punch)
--   4. one call for many: bulk approval of requests and the journal import, with the same checks as one at a time
--   5. webhooks: the company owner / admins see in the bell when deliveries to an address were given up (once per address per day)
--   6. uploads: an allowed list of file types and extensions and a size ceiling, checked by the database on every attachment table
--      (not only by the browser's file picker), and the same list and limit set on the Storage bucket «files»

/* ================= 1. server-side errors ================= */
create table if not exists public.server_errors (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  src text not null check (src in ('rpc', 'edge', 'cron', 'job')),
  fn text not null check (fn ~ '^[a-z0-9_.:-]{1,64}$'),
  code text not null check (code ~ '^[A-Z0-9]{1,10}$'),
  status int check (status is null or status between 0 and 999),
  company_id uuid references public.companies(id) on delete set null,
  user_id uuid
);
create index if not exists server_errors_at on public.server_errors(at);
create index if not exists server_errors_user on public.server_errors(user_id, at);
create index if not exists server_errors_company_id_fk on public.server_errors(company_id);
alter table public.server_errors enable row level security;   -- read only through platform_server_errors
revoke all on public.server_errors from public, anon, authenticated;

-- the inner writer (database jobs, edge functions): never called by a person
create or replace function public.srv_err_note(p_src text, p_fn text, p_code text, p_status int default null, p_company uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_src not in ('rpc', 'edge', 'cron', 'job') or coalesce(p_fn, '') !~ '^[a-z0-9_.:-]{1,64}$' then return; end if;
  -- at most 200 rows an hour from one source and function: a loop that fails every minute does not fill the table
  if (select count(*) from public.server_errors where src = p_src and fn = p_fn and at > now() - interval '1 hour') >= 200 then return; end if;
  insert into public.server_errors(src, fn, code, status, company_id)
  values (p_src, p_fn, case when upper(coalesce(p_code, '')) ~ '^[A-Z0-9]{1,10}$' then upper(p_code) else 'ERR' end,
          case when p_status between 0 and 999 then p_status end, p_company);
end $$;
revoke all on function public.srv_err_note(text, text, text, int, uuid) from public, anon, authenticated;

-- the app reports a failed call (a code that points at a fault, not a refusal the user can fix: core.js srvErrWorth)
create or replace function public.log_server_error(p_company uuid, p_fn text, p_code text, p_status int) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid := (select auth.uid());
begin
  if u is null then return; end if;
  if coalesce(p_fn, '') !~ '^[a-z0-9_]{1,63}$' or coalesce(p_code, '') !~ '^[A-Z0-9]{1,10}$' then return; end if;
  if (select count(*) from public.server_errors where user_id = u and at > now() - interval '1 hour') >= 30 then return; end if;
  insert into public.server_errors(src, fn, code, status, company_id, user_id)
  values ('rpc', p_fn, p_code, case when p_status between 0 and 999 then p_status end,
          case when exists(select 1 from public.members m where m.company_id = p_company and m.user_id = u) then p_company end, u);
end $$;
revoke all on function public.log_server_error(uuid, text, text, int) from public, anon;
grant execute on function public.log_server_error(uuid, text, text, int) to authenticated;

-- the Edge Functions (pay, zatca, files, translate, lawfirm, msmail) report a failure with the service key only
create or replace function public.log_edge_error(p_fn text, p_code text, p_status int) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.srv_err_note('edge', p_fn, p_code, p_status, null);
end $$;
revoke all on function public.log_edge_error(text, text, int) from public, anon, authenticated;
do $$ begin
  if exists(select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.log_edge_error(text, text, int) to service_role';
  end if;
end $$;

/* ================= 2. job heartbeats and the figures the alerts read ================= */
create table if not exists public.job_beats (
  job text primary key check (job ~ '^[a-z0-9_-]{1,40}$'),
  last_at timestamptz not null default now(),
  last_ok_at timestamptz,
  status text check (status is null or length(status) <= 20),
  runs bigint not null default 0
);
alter table public.job_beats enable row level security;
revoke all on public.job_beats from public, anon, authenticated;
create table if not exists public.platform_alert_log (
  kind text primary key check (kind ~ '^[a-z0-9_]{1,40}$'),
  at timestamptz not null default now(),
  times int not null default 1
);
alter table public.platform_alert_log enable row level security;
revoke all on public.platform_alert_log from public, anon, authenticated;

-- the workflows (database secret, never a signed-in user): «I ran», with the run's result
create or replace function public.job_beat(p_job text, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare st text := lower(left(coalesce(nullif(btrim(p_status), ''), 'success'), 20));
begin
  if coalesce(p_job, '') !~ '^[a-z0-9_-]{1,40}$' then raise exception 'job name'; end if;
  insert into public.job_beats(job, last_at, last_ok_at, status, runs) values (p_job, now(), case when st = 'success' then now() end, st, 1)
  on conflict (job) do update set last_at = now(), status = excluded.status, runs = public.job_beats.runs + 1,
    last_ok_at = case when excluded.status = 'success' then now() else public.job_beats.last_ok_at end;
end $$;
revoke all on function public.job_beat(text, text) from public, anon, authenticated;

-- what the uptime workflow alerts on (counts only); read with the database secret
create or replace function public.ops_health() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'beats', coalesce((select jsonb_object_agg(b.job, jsonb_build_object('age_min', floor(extract(epoch from now() - b.last_at) / 60)::int,
                 'ok_age_min', case when b.last_ok_at is not null then floor(extract(epoch from now() - b.last_ok_at) / 60)::int end, 'status', b.status)) from public.job_beats b), '{}'),
    'ce', jsonb_build_object(
      'h1', (select count(*) from public.client_errors e where e.at > now() - interval '1 hour'),
      'users', (select count(distinct e.user_id) from public.client_errors e where e.at > now() - interval '1 hour'),
      'cos', (select count(distinct e.company_id) from public.client_errors e where e.at > now() - interval '1 hour'),
      'avg', round((select count(*) from public.client_errors e where e.at > now() - interval '7 days 1 hour' and e.at <= now() - interval '1 hour') / 168.0, 2)),
    'se', jsonb_build_object(
      'h1', (select count(*) from public.server_errors e where e.at > now() - interval '1 hour'),
      'users', (select count(distinct e.user_id) from public.server_errors e where e.at > now() - interval '1 hour'),
      'avg', round((select count(*) from public.server_errors e where e.at > now() - interval '7 days 1 hour' and e.at <= now() - interval '1 hour') / 168.0, 2),
      'top', coalesce((select jsonb_agg(x) from (select e.src, e.fn, e.code, count(*) n from public.server_errors e where e.at > now() - interval '1 hour'
                        group by 1, 2, 3 order by 4 desc limit 5) x), '[]')),
    'sent', coalesce((select jsonb_object_agg(a.kind, floor(extract(epoch from now() - a.at) / 60)::int) from public.platform_alert_log a), '{}'))
$$;
revoke all on function public.ops_health() from public, anon, authenticated;
create or replace function public.ops_alert_sent(p_kind text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(p_kind, '') !~ '^[a-z0-9_]{1,40}$' then raise exception 'alert kind'; end if;
  insert into public.platform_alert_log(kind, at) values (p_kind, now())
  on conflict (kind) do update set at = now(), times = public.platform_alert_log.times + 1;
end $$;
revoke all on function public.ops_alert_sent(text) from public, anon, authenticated;

-- the admin site's «أخطاء النظام»: server errors grouped, and when each job last ran
create or replace function public.platform_server_errors(p_days int default 7) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d int := least(greatest(coalesce(p_days, 7), 1), 90);
begin
  perform public.platform_guard();
  return jsonb_build_object(
    'errors', coalesce((select jsonb_agg(x order by x.last_at desc) from (
        select e.src, e.fn, e.code, max(e.status) status, count(*)::int times, count(distinct e.user_id)::int users, count(distinct e.company_id)::int companies, max(e.at) last_at
          from public.server_errors e where e.at > now() - make_interval(days => d) group by e.src, e.fn, e.code order by max(e.at) desc limit 200) x), '[]'),
    'beats', coalesce((select jsonb_agg(jsonb_build_object('job', b.job, 'last_at', b.last_at, 'last_ok_at', b.last_ok_at, 'status', b.status, 'runs', b.runs) order by b.job) from public.job_beats b), '[]'));
end $$;
revoke all on function public.platform_server_errors(int) from public, anon;
grant execute on function public.platform_server_errors(int) to authenticated;

-- cron_tick (0339) again: the same jobs, now a swallowed error is kept in server_errors, the notify workflow that stopped
-- running (no heartbeat for 30 minutes) is noted once an hour, and old log rows (90 days) are trimmed
create or replace function public.cron_tick() returns jsonb
language plpgsql security definer set search_path = public as $$
declare k public.job_kick; tok text; out jsonb := '{}'; n int;
begin
  begin n := public.idle_sessions_end(); out := out || jsonb_build_object('idle', n);
  exception when others then out := out || '{"idle":"error"}'; perform public.srv_err_note('cron', 'idle_sessions_end', sqlstate); end;
  begin n := public.doc_shares_sweep(); out := out || jsonb_build_object('shares', n);
  exception when others then out := out || '{"shares":"error"}'; perform public.srv_err_note('cron', 'doc_shares_sweep', sqlstate); end;
  begin
    if exists(select 1 from public.job_beats b where b.job = 'notify' and b.last_at < now() - interval '30 minutes')
       and not exists(select 1 from public.server_errors e where e.src = 'cron' and e.fn = 'notify' and e.code = 'LATE' and e.at > now() - interval '1 hour') then
      perform public.srv_err_note('cron', 'notify', 'LATE'); out := out || '{"notify_late":true}';
    end if;
    delete from public.server_errors where at < now() - interval '90 days';
    delete from public.kiosk_punch_keys where at < now() - interval '30 days';
  exception when others then perform public.srv_err_note('cron', 'housekeeping', sqlstate);
  end;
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
      exception when others then out := out || '{"kick":"error"}'; perform public.srv_err_note('cron', 'kick', sqlstate);
      end;
    end if;
  end if;
  return out;
end $$;
revoke all on function public.cron_tick() from public, anon, authenticated;

/* ================= 3. kiosk punch: once, even when sent again ================= */
-- the tablet makes a key for every punch (a random UUID) and keeps it with a punch waiting for the connection; the same key
-- again returns the first answer instead of recording a second punch (audit item 1: a lost answer used to mean a resend)
create table if not exists public.kiosk_punch_keys (
  kiosk_id uuid not null references public.att_kiosks(id) on delete cascade,
  key uuid not null,
  emp_no text not null,
  result jsonb not null,
  at timestamptz not null default now(),
  primary key (kiosk_id, key)
);
create index if not exists kiosk_punch_keys_at on public.kiosk_punch_keys(at);
alter table public.kiosk_punch_keys enable row level security;
revoke all on public.kiosk_punch_keys from public, anon, authenticated;

create or replace function public.kiosk_punch_k(p_token text, p_emp_no text, p_pin text, p_photo text, p_at timestamptz, p_key uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare kid uuid; r jsonb; was public.kiosk_punch_keys; no text := lower(btrim(coalesce(p_emp_no, '')));
begin
  if p_key is null then return public.kiosk_punch_at(p_token, p_emp_no, p_pin, p_photo, p_at); end if;
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then raise exception 'الكشك غير متاح'; end if;
  select id into kid from public.att_kiosks where token = p_token and active;
  if kid is null then raise exception 'الكشك غير متاح'; end if;
  perform pg_advisory_xact_lock(hashtextextended(kid::text || ':' || p_key::text, 343));   -- two copies at the same moment wait for each other
  select * into was from public.kiosk_punch_keys where kiosk_id = kid and key = p_key;
  if found then
    if was.emp_no <> no then raise exception 'الكشك غير متاح'; end if;   -- a key belongs to one punch of one person
    return was.result || '{"dup": true}';
  end if;
  r := public.kiosk_punch_at(p_token, p_emp_no, p_pin, p_photo, p_at);
  if coalesce((r->>'ok')::boolean, false) then
    insert into public.kiosk_punch_keys(kiosk_id, key, emp_no, result) values (kid, p_key, no, r) on conflict do nothing;
  end if;
  return r;
end $$;
revoke all on function public.kiosk_punch_k(text, text, text, text, timestamptz, uuid) from public;
grant execute on function public.kiosk_punch_k(text, text, text, text, timestamptz, uuid) to anon, authenticated;

/* ================= 4. one call for many (same checks as one at a time) ================= */
-- bulk approval on «الاعتمادات»: each request through decide_request as the caller (invoker), its own result per request
create or replace function public.decide_requests_bulk(p_ids uuid[], p_note text default null) returns jsonb
language plpgsql security invoker set search_path = public as $$
declare i uuid; ok int := 0; bad jsonb := '[]';
begin
  if coalesce(cardinality(p_ids), 0) = 0 then return jsonb_build_object('ok', 0, 'bad', bad); end if;
  if cardinality(p_ids) > 200 then raise exception 'الحد 200 طلب في الدفعة الواحدة'; end if;
  foreach i in array (select array_agg(distinct x) from unnest(p_ids) x) loop
    begin
      perform public.decide_request(i, true, p_note); ok := ok + 1;
    exception when others then bad := bad || jsonb_build_object('id', i, 'msg', left(sqlerrm, 300));
    end;
  end loop;
  return jsonb_build_object('ok', ok, 'bad', bad);
end $$;
revoke all on function public.decide_requests_bulk(uuid[], text) from public, anon;
grant execute on function public.decide_requests_bulk(uuid[], text) to authenticated;

-- the journal import: up to 200 entries in one call, all or none (jd_save checks the permission and every line as before)
create or replace function public.jd_save_bulk(p_company uuid, p_docs jsonb, p_submit boolean) returns int
language plpgsql security invoker set search_path = public as $$
declare x jsonb; n int := 0;
begin
  if jsonb_typeof(p_docs) is distinct from 'array' or jsonb_array_length(p_docs) = 0 then raise exception 'لا توجد قيود'; end if;
  if jsonb_array_length(p_docs) > 200 then raise exception 'الحد 200 قيد في الدفعة الواحدة'; end if;
  for x in select v from jsonb_array_elements(p_docs) v loop
    n := n + 1;
    begin
      perform public.jd_save(p_company, null, x, coalesce(p_submit, false));
    exception when others then
      -- the row number for the user; a permission refusal keeps its code (the app shows «غير مصرح»)
      if sqlstate = '42501' then raise; end if;
      raise exception 'القيد رقم %: %', n, replace(sqlerrm, 'WAAD_APPR', '');
    end;
  end loop;
  return n;
end $$;
revoke all on function public.jd_save_bulk(uuid, jsonb, boolean) from public, anon;
grant execute on function public.jd_save_bulk(uuid, jsonb, boolean) to authenticated;

/* ================= 5. webhooks given up: told in the bell ================= */
create table if not exists public.webhook_dead_notes (
  endpoint_id uuid not null references public.webhook_endpoints(id) on delete cascade,
  day date not null,
  company_id uuid not null references public.companies(id) on delete cascade,
  n int not null default 1,
  at timestamptz not null default now(),
  primary key (endpoint_id, day)
);
create index if not exists webhook_dead_notes_co on public.webhook_dead_notes(company_id, day);
alter table public.webhook_dead_notes enable row level security;   -- read through webhook_dead_alerts
revoke all on public.webhook_dead_notes from public, anon, authenticated;

-- one notice per address per day, however many deliveries were given up that day (n counts them)
create or replace function public.wh_dead_note() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.webhook_dead_notes(endpoint_id, day, company_id) values (new.endpoint_id, public.riyadh_today(), new.company_id)
  on conflict (endpoint_id, day) do update set n = public.webhook_dead_notes.n + 1;
  return new;
end $$;
revoke all on function public.wh_dead_note() from public, anon, authenticated;
drop trigger if exists webhook_dead_note on public.webhook_deliveries;
create trigger webhook_dead_note after update of dead_at on public.webhook_deliveries
  for each row when (old.dead_at is null and new.dead_at is not null) execute function public.wh_dead_note();

create or replace function public.webhook_dead_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('endpoint', n.endpoint_id, 'host', substring(w.url from '^https://([^/:?#]+)'), 'day', n.day, 'n', n.n) order by n.day desc)
    from public.webhook_dead_notes n join public.webhook_endpoints w on w.id = n.endpoint_id
   where n.company_id = p_company and n.day >= public.riyadh_today() - 1), '[]');
end $$;
revoke all on function public.webhook_dead_alerts(uuid) from public, anon;
grant execute on function public.webhook_dead_alerts(uuid) to authenticated;

/* ================= 6. uploads: allowed types and sizes, checked by the server ================= */
-- the types any attachment may have (the same list as ALLOWED_MIME in supabase/functions/_shared/files.ts). Never a page, a picture
-- that can carry a script (SVG) or a program: those could run in the system's own address when opened. «application/octet-stream»
-- (the browser did not know the type) passes only with an allowed extension or none, and the file's first bytes are looked at
create or replace function public.file_mime_ok(p_mime text) returns boolean language sql immutable set search_path = public as $$
  select coalesce(nullif(btrim(split_part(lower(p_mime), ';', 1)), ''), 'application/octet-stream') = any (array[
    'application/pdf', 'image/jpeg', 'image/jpg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif', 'image/bmp', 'image/tiff',
    'text/plain', 'text/csv', 'text/xml', 'application/xml', 'application/json', 'application/zip', 'application/x-zip-compressed', 'application/rtf', 'text/rtf',
    'application/msword', 'application/vnd.ms-excel', 'application/vnd.ms-powerpoint', 'application/vnd.ms-outlook', 'message/rfc822',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation', 'application/vnd.oasis.opendocument.text',
    'application/vnd.oasis.opendocument.spreadsheet', 'application/vnd.oasis.opendocument.presentation',
    'audio/mpeg', 'audio/mp4', 'audio/x-m4a', 'video/mp4', 'application/octet-stream'])
$$;
-- the extensions (a name's last «.xyz» with a letter in it; «.940» / «.053» bank statements and names without one pass)
create or replace function public.file_ext_ok(p_name text) returns boolean language sql immutable set search_path = public as $$
  select x is null or x !~ '[a-z]' or x = any (array['pdf','jpg','jpeg','png','webp','gif','heic','heif','bmp','tif','tiff','txt','csv','xml','json','zip','rtf',
    'doc','docx','xls','xlsx','ppt','pptx','odt','ods','odp','msg','eml','mp3','m4a','mp4','xer','sta','mt940','dat'])
  from (select lower(substring(btrim(coalesce(p_name, '')) from '\.([A-Za-z0-9]{1,8})$')) x) e
$$;
-- why a file is refused (null = accepted): its type, its extension, or its first bytes being a web page / SVG / script
create or replace function public.file_refusal(p_name text, p_mime text, p_head text) returns text language plpgsql immutable set search_path = public as $$
declare h text;
begin
  if not public.file_mime_ok(p_mime) or not public.file_ext_ok(p_name) then return 'نوع الملف غير مقبول'; end if;
  if p_head is not null then
    begin h := lower(convert_from(decode(substring(p_head from 1 for (length(p_head) / 4) * 4), 'base64'), 'SQL_ASCII'));
    exception when others then h := null; end;
    if h ~ '^[[:space:]]*<(!doctype|html|svg|script|body|iframe)' or h ~ '^[[:space:]]*<\?xml[^>]*>[[:space:]]*<svg' then return 'نوع الملف غير مقبول'; end if;
  end if;
  return null;
end $$;
-- the trigger on every table that keeps an attachment; its arguments name the file-name, type and data columns of that table.
-- A new or changed file, or a new name / type: moving a stored file to Storage (data cleared) or editing other columns never trips it
create or replace function public.file_type_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare nm text; mi text; hd text; n bigint; onm text; omi text; od boolean;
begin
  execute format('select ($1).%I::text, ($1).%I::text, left(($1).%I, 64), length(($1).%I)::bigint', tg_argv[0], tg_argv[1], tg_argv[2], tg_argv[2]) into nm, mi, hd, n using new;
  if tg_op = 'UPDATE' then
    execute format('select ($1).%I::text, ($1).%I::text, ($1).%I is not distinct from ($2).%I', tg_argv[0], tg_argv[1], tg_argv[2], tg_argv[2]) into onm, omi, od using old, new;
    if onm is not distinct from nm and omi is not distinct from mi and (od or hd is null) then return new; end if;
    if od then hd := null; n := 0; end if;   -- a rename of a kept file: its name and type are checked, its content was already
  end if;
  if coalesce(n, 0) * 3 / 4 > 15728640 then raise exception 'الملف أكبر من الحد المسموح (15 ميجابايت)' using errcode = '22023'; end if;
  if public.file_refusal(nm, mi, hd) is not null then raise exception 'نوع الملف غير مقبول' using errcode = '22023'; end if;
  return new;
end $$;
revoke all on function public.file_mime_ok(text), public.file_ext_ok(text), public.file_refusal(text, text, text), public.file_type_guard() from public, anon, authenticated;
do $ft$
declare t text; c text[];
begin
  foreach t in array public.file_tables() || array['announcement_files','chat_files','corp_card_receipts','corr_files','fleet_files','wb_files','vendor_q_files','csa_items'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    c := case t when 'csa_items' then array['file_name','file_mime','file_data'] when 'vendor_q_files' then array['name','mime','data']
                when 'wb_files' then array['name','mime','data'] else array['file_name','mime','data'] end;
    execute format('drop trigger if exists ab_file_type on public.%I', t);
    execute format('create trigger ab_file_type before insert or update of %I, %I, %I on public.%I for each row execute function public.file_type_guard(%L, %L, %L)',
                   c[1], c[2], c[3], t, c[1], c[2], c[3]);
  end loop;
end $ft$;
-- the private bucket: the same types and the largest file any table takes (Supabase only; the test database has no storage schema)
do $bk$ begin
  if to_regclass('storage.buckets') is not null then
    execute $q$update storage.buckets set file_size_limit = 15728640, allowed_mime_types = array['application/pdf', 'image/jpeg', 'image/jpg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif', 'image/bmp', 'image/tiff',
      'text/plain', 'text/csv', 'text/xml', 'application/xml', 'application/json', 'application/zip', 'application/x-zip-compressed', 'application/rtf', 'text/rtf',
      'application/msword', 'application/vnd.ms-excel', 'application/vnd.ms-powerpoint', 'application/vnd.ms-outlook', 'message/rfc822',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation', 'application/vnd.oasis.opendocument.text',
      'application/vnd.oasis.opendocument.spreadsheet', 'application/vnd.oasis.opendocument.presentation',
      'audio/mpeg', 'audio/mp4', 'audio/x-m4a', 'video/mp4', 'application/octet-stream'] where id = 'files'$q$;
  end if;
exception when others then raise notice 'bucket limits not set here: the files function sets them when it creates the bucket';   -- never stops the deploy
end $bk$;

-- a read-only company (0294) still has its errors and its webhook notices recorded
do $ro$
declare a text[] := public.ro_exempt(); t text;
begin
  foreach t in array array['server_errors', 'webhook_dead_notes'] loop
    if not t = any(a) then a := array_append(a, t); end if;
  end loop;
  execute format('create or replace function public.ro_exempt() returns text[] language sql immutable set search_path = public as %L',
                 'select ' || quote_literal(a::text) || '::text[]');
end $ro$;
revoke all on function public.ro_exempt() from public, anon, authenticated;

notify pgrst, 'reload schema';
