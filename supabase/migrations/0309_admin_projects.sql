-- 0309: administrative services, internal communication and projects — the consultant's «ناقصة» list (2026-12-22, batch b8).
-- Nothing here states a law: every rule a company may want differently is a setting, and articles are quoted only from site/kb.
-- What it does:
--   0. A paying subscription is approved with its plan (before, approving without one opened every department through tier_ok).
--   1. Team chat keeps everything: a deleted message shows «حُذفت هذه الرسالة» and its text is kept, an edit keeps the earlier text;
--      channels are archived, never deleted; only managers open company-wide channels; read-only (announcement) channels; replies and
--      @mentions; a message up the line (manager, then the manager's manager by a company rule). The kept text is read only by the
--      owner or the people the owner names, when the company turns that on, each reading with its reason written down. Never the
--      platform admin, never through exports, search or the audit log. Translation (0248) is unchanged.
--   2. Announcements to branches, roles and several departments, files, a required acknowledgement, every edit kept, nothing erased;
--      circulars with a number, an effective date and acknowledgements; top management (0305) may publish.
--   3. Correspondence register (incoming / outgoing, yearly numbers, confidentiality, scans) and general letters with an in-system signature.
--   4. Company documents per branch with a person responsible for renewal; meeting rooms: repeated bookings, invited people, private
--      meetings, rooms that need approval; visitors per branch with a monthly report; service contracts with service levels and reviews;
--      stationery requests issued from stock; physical security incidents; administrative service requests with a team, a due time and a
--      closing note; vehicles handed over as custody with the driver's licence checked; fire-safety inspection templates.
--   5. Projects: portfolio status (time, cost, scope) by department, customer and manager; closing checklist, lessons learned and the
--      project's cost centre locked on closing; dependency types with lags and working days; cost budget by line and cost type;
--      milestone billing; safety incidents and intellectual property per project; research and development projects with their phases.
-- Existing companies keep what they had unless they choose otherwise, with two exceptions listed in the changelog: company-wide chat
-- channels are opened by managers only, and a deleted chat message is kept.

create or replace function public.b8_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0309: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.b8_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 0. a subscription without a plan =================
-- tier_ok (0242) opens every department while plan_id is empty, and platform_approve could accept a company as a paying subscription
-- without choosing a plan. A subscription is now approved with its plan (the admin picks it in the approval form); a trial needs none.
-- Rows that are already active without a plan keep what they have (no change for existing companies); the admin sets their plan.
do $b8$ begin perform public.b8_patch('public.platform_approve(uuid, text, integer)'::regprocedure, array[
  'if p_days is not null and (p_days < 1 or p_days > 3660) then',
  'if p_status = ''active'' and (select s.plan_id from public.company_subscriptions s where s.company_id = p_company) is null then raise exception ''اختر الباقة قبل قبول الاشتراك''; end if;
  if p_days is not null and (p_days < 1 or p_days > 3660) then']); end $b8$;
create or replace function public.platform_approve(p_company uuid, p_status text, p_days integer, p_plan uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pl public.platform_plans;
begin
  perform public.platform_need('subs');
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_plan is not null then
    select * into pl from public.platform_plans where id = p_plan and active;
    if not found then raise exception 'الباقة غير موجودة'; end if;
    update public.company_subscriptions set plan_id = pl.id where company_id = p_company;
  end if;
  perform public.platform_approve(p_company, p_status, p_days);
  if p_plan is not null and p_status = 'active' then update public.company_subscriptions set plan = pl.name where company_id = p_company; end if;
end $$;
revoke all on function public.platform_approve(uuid, text, integer, uuid) from public, anon;
grant execute on function public.platform_approve(uuid, text, integer, uuid) to authenticated;

-- ================= 1. team chat keeps its record =================
alter table public.companies add column if not exists chat_review_on boolean not null default false;      -- the kept text may be read (owner + named people)
alter table public.companies add column if not exists chat_reviewers uuid[] not null default '{}';        -- users the owner names (compliance)
alter table public.companies add column if not exists chat_channels_by text not null default 'managers' check (chat_channels_by in ('managers','all'));
alter table public.companies add column if not exists chat_skip_level text not null default 'copy' check (chat_skip_level in ('copy','open'));
alter table public.chat_channels add column if not exists archived_at timestamptz;
alter table public.chat_channels add column if not exists archived_by uuid;
alter table public.chat_channels add column if not exists post_by text not null default 'all' check (post_by in ('all','admins'));
alter table public.chat_posts drop constraint if exists chat_posts_body_check;
alter table public.chat_posts add column if not exists deleted_at timestamptz;
alter table public.chat_posts add column if not exists deleted_by uuid;
alter table public.chat_posts add column if not exists edited_at timestamptz;
alter table public.chat_posts add column if not exists changed_at timestamptz;
alter table public.chat_posts add column if not exists reply_to bigint references public.chat_posts(id) on delete set null;
alter table public.chat_posts add column if not exists mentions uuid[] not null default '{}';
alter table public.chat_posts add constraint chat_posts_body_check check (deleted_at is not null or length(btrim(body)) between 1 and 4000);
create index if not exists chat_posts_changed on public.chat_posts(channel_id, changed_at) where changed_at is not null;
create index if not exists chat_posts_reply_to_fk on public.chat_posts(reply_to);
create index if not exists chat_posts_mentions on public.chat_posts using gin(mentions);
-- the earlier text of an edited or deleted message: written by the functions below only, read through chat_kept() only
create table if not exists public.chat_post_versions (
  id bigint generated always as identity primary key,
  post_id bigint not null references public.chat_posts(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('edit','delete')),
  body text not null,
  by_user uuid not null, at timestamptz not null default now()
);
create index if not exists chat_post_versions_post on public.chat_post_versions(post_id, id);
create index if not exists chat_post_versions_company_id_fk on public.chat_post_versions(company_id);
-- who read a kept text, when and why
create table if not exists public.chat_review_log (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  post_id bigint not null references public.chat_posts(id) on delete cascade,
  by_user uuid not null, by_name text, reason text not null, at timestamptz not null default now()
);
create index if not exists chat_review_log_company on public.chat_review_log(company_id, at desc);
create index if not exists chat_review_log_post_id_fk on public.chat_review_log(post_id);

-- nothing of the chat is erased: no direct delete or edit, and the rows survive anything but the company's own deletion
drop policy if exists cp_del on public.chat_posts;
drop policy if exists cc_del on public.chat_channels;
revoke delete, update on public.chat_posts from authenticated;
revoke delete on public.chat_channels from authenticated;
create or replace function public.chat_keep() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' and not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
  if tg_op = 'DELETE' then raise exception 'المحادثة لا تُحذف: احذف الرسالة لتظهر «حُذفت هذه الرسالة» أو أرشف القناة'; end if;
  return new;
end $$;
revoke all on function public.chat_keep() from public, anon, authenticated;
drop trigger if exists chat_keep on public.chat_posts;
create trigger chat_keep before delete on public.chat_posts for each row execute function public.chat_keep();
drop trigger if exists chat_keep on public.chat_channels;
create trigger chat_keep before delete on public.chat_channels for each row execute function public.chat_keep();
create or replace function public.chat_log_keep() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' and not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
  raise exception 'سجل المحادثة المحفوظ لا يُعدَّل ولا يُحذف';
end $$;
revoke all on function public.chat_log_keep() from public, anon, authenticated;
alter table public.chat_post_versions enable row level security;   -- no rule: read through chat_kept() only
alter table public.chat_review_log enable row level security;      -- no rule: read through chat_review_trail() only
revoke all on public.chat_post_versions, public.chat_review_log from anon, authenticated;
create trigger chat_post_versions_keep before update or delete on public.chat_post_versions for each row execute function public.chat_log_keep();
create trigger chat_review_log_keep before update or delete on public.chat_review_log for each row execute function public.chat_log_keep();

-- who may write in a channel: an archived channel is read-only; an announcement channel takes posts from its maker and the owner/admin
create or replace function public.chat_can_post(p_channel uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select c.archived_at is null and (c.post_by = 'all' or c.created_by = (select auth.uid()) or public.has_role(c.company_id, array['owner','admin']))
                     from public.chat_channels c where c.id = p_channel and c.id in (select public.my_chat_ids())), false) $$;
drop policy if exists cp_ins on public.chat_posts;
create policy cp_ins on public.chat_posts for insert with check (user_id = (select auth.uid()) and channel_id in (select public.my_chat_ids()) and public.chat_can_post(channel_id)
  and deleted_at is null and edited_at is null and changed_at is null
  and exists(select 1 from public.chat_channels c where c.id = chat_posts.channel_id and c.company_id = chat_posts.company_id));
-- the reply and the mentions are checked on the way in: same channel, and people of the company only
create or replace function public.chat_post_in() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.reply_to is not null and not exists(select 1 from public.chat_posts p where p.id = new.reply_to and p.channel_id = new.channel_id) then
    raise exception 'الرد على رسالة من نفس المحادثة'; end if;
  new.mentions := coalesce(array(select distinct m.user_id from public.members m where m.company_id = new.company_id and m.user_id = any(coalesce(new.mentions, '{}')) and m.user_id <> new.user_id), '{}');
  return new;
end $$;
revoke all on function public.chat_post_in() from public, anon, authenticated;
drop trigger if exists chat_post_in on public.chat_posts;
create trigger chat_post_in before insert on public.chat_posts for each row execute function public.chat_post_in();

-- company-wide channels: managers, HR and the owner/admin open them unless the company lets everyone
create or replace function public.chat_mgr_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.chat_is_manager(m.company_id) $$;
drop policy if exists cc_ins on public.chat_channels;
create policy cc_ins on public.chat_channels for insert with check (company_id in (select public.my_cos()) and kind = 'channel' and members is null and created_by = (select auth.uid())
  and archived_at is null and (post_by = 'all' or company_id in (select public.role_cos(array['owner','admin'])) or company_id in (select public.chat_mgr_cos()))
  and ((select c.chat_channels_by from public.companies c where c.id = chat_channels.company_id) = 'all' or company_id in (select public.chat_mgr_cos()) or company_id in (select public.role_cos(array['hr']))));
drop policy if exists cc_upd on public.chat_channels;
create policy cc_upd on public.chat_channels for update using (kind = 'channel' and archived_at is null and (created_by = (select auth.uid()) or company_id in (select public.role_cos(array['owner','admin','hr']))))
  with check (kind = 'channel' and members is null and archived_at is null);
revoke update on public.chat_channels from authenticated;
grant update (name, post_by) on public.chat_channels to authenticated;

-- a message is edited by its writer; the earlier text is kept
create or replace function public.chat_post_edit(p_post bigint, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare p public.chat_posts;
begin
  select * into p from public.chat_posts where id = p_post for update;
  if not found or p.user_id is distinct from (select auth.uid()) or not public.is_member(p.company_id) or p.channel_id not in (select public.my_chat_ids()) then raise exception 'يعدّل الرسالة كاتبها' using errcode = '42501'; end if;
  if p.deleted_at is not null then raise exception 'الرسالة محذوفة'; end if;
  if not public.chat_can_post(p.channel_id) then raise exception 'المحادثة للقراءة فقط'; end if;
  if length(btrim(coalesce(p_body, ''))) not between 1 and 4000 then raise exception 'اكتب الرسالة'; end if;
  if btrim(p_body) = p.body then return; end if;
  insert into public.chat_post_versions(post_id, company_id, kind, body, by_user) values (p.id, p.company_id, 'edit', p.body, (select auth.uid()));
  update public.chat_posts set body = btrim(p_body), edited_at = now(), changed_at = now() where id = p.id;
  delete from public.msg_tr where src = 'chat' and ref = p.id::text;    -- the cached translation of the old text
end $$;
-- a message is deleted by its writer (or, in a company-wide channel, by the owner/admin): the others see «حُذفت هذه الرسالة», the text is kept
create or replace function public.chat_post_delete(p_post bigint) returns void
language plpgsql security definer set search_path = public as $$
declare p public.chat_posts; c public.chat_channels;
begin
  select * into p from public.chat_posts where id = p_post for update;
  if not found then raise exception 'الرسالة غير موجودة' using errcode = 'P0002'; end if;
  select * into c from public.chat_channels where id = p.channel_id;
  if not public.is_member(p.company_id) or p.channel_id not in (select public.my_chat_ids())
     or not (p.user_id = (select auth.uid()) or (c.kind = 'channel' and public.has_role(p.company_id, array['owner','admin']))) then
    raise exception 'يحذف الرسالة كاتبها' using errcode = '42501'; end if;
  if p.deleted_at is not null then return; end if;
  insert into public.chat_post_versions(post_id, company_id, kind, body, by_user) values (p.id, p.company_id, 'delete', p.body, (select auth.uid()));
  update public.chat_posts set body = '', mentions = '{}', deleted_at = now(), deleted_by = (select auth.uid()), changed_at = now() where id = p.id;
  delete from public.msg_tr where src = 'chat' and ref = p.id::text;
end $$;
-- a channel is archived (read-only, still there) instead of deleted
create or replace function public.chat_channel_archive(p_channel uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.chat_channels;
begin
  select * into c from public.chat_channels where id = p_channel for update;
  if not found or c.kind not in ('channel','group') or not public.is_member(c.company_id)
     or not (c.created_by = (select auth.uid()) or (c.kind = 'channel' and public.has_role(c.company_id, array['owner','admin','hr']))) then
    raise exception 'يؤرشف القناة من أنشأها أو مدير النظام' using errcode = '42501'; end if;
  update public.chat_channels set archived_at = coalesce(archived_at, now()), archived_by = coalesce(archived_by, (select auth.uid())) where id = c.id;
end $$;
-- the new and changed messages since the last look (security invoker: the reader's own rules apply)
create or replace function public.chat_since(p_channel uuid, p_after bigint, p_since timestamptz) returns setof public.chat_posts
language sql stable security invoker set search_path = public as $$
  select * from public.chat_posts where channel_id = p_channel and (id > coalesce(p_after, 0) or (p_since is not null and changed_at > p_since)) order by id limit 300 $$;
-- unread mentions of me, for the bell
create or replace function public.chat_mentions(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('channel', p.channel_id, 'post', p.id, 'at', p.at) order by p.id desc), '[]') from (
    select p.* from public.chat_posts p where p.company_id = p_company and public.is_member(p_company) and (select auth.uid()) = any(p.mentions) and p.deleted_at is null
       and p.channel_id in (select public.my_chat_ids())
       and p.id > coalesce((select r.last_id from public.chat_reads r where r.channel_id = p.channel_id and r.user_id = (select auth.uid())), 0) order by p.id desc limit 20) p $$;
-- the owner turns the review on and names who may read kept texts (members of the company only)
create or replace function public.chat_review_set(p_company uuid, p_on boolean, p_users uuid[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner']);
  update public.companies set chat_review_on = coalesce(p_on, false),
    chat_reviewers = coalesce((select array_agg(distinct m.user_id) from public.members m where m.company_id = p_company and m.user_id = any(coalesce(p_users, '{}'))), '{}')
   where id = p_company;
end $$;
create or replace function public.chat_reviewer(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select c.chat_review_on from public.companies c where c.id = p_company), false) and public.is_member(p_company)
     and (public.has_role(p_company, array['owner']) or coalesce((select auth.uid()) = any(coalesce((select c.chat_reviewers from public.companies c where c.id = p_company), '{}'::uuid[])), false)) $$;
-- the kept texts of one message, with the reason the reader gives (written down before anything is shown)
create or replace function public.chat_kept(p_post bigint, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p public.chat_posts;
begin
  select * into p from public.chat_posts where id = p_post;
  if not found or not public.chat_reviewer(p.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'اكتب سبب الاطلاع (رقم التحقيق أو القرار)'; end if;
  insert into public.chat_review_log(company_id, post_id, by_user, by_name, reason) values (p.company_id, p.id, (select auth.uid()),
    (select coalesce(e.full_name, split_part(u.email::text, '@', 1)) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p.company_id left join public.employees e on e.id = m.employee_id where u.id = (select auth.uid())),
    left(btrim(p_reason), 500));
  return jsonb_build_object('post', p.id, 'channel', p.channel_id, 'by', p.user_id, 'at', p.at, 'deleted_at', p.deleted_at, 'deleted_by', p.deleted_by, 'edited_at', p.edited_at, 'now', p.body,
    'versions', coalesce((select jsonb_agg(jsonb_build_object('kind', v.kind, 'body', v.body, 'by', v.by_user, 'at', v.at) order by v.id) from public.chat_post_versions v where v.post_id = p.id), '[]'));
end $$;
-- the trail of who read what, for the owner and the named people
create or replace function public.chat_review_trail(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.chat_reviewer(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('post', l.post_id, 'by', l.by_name, 'reason', l.reason, 'at', l.at) order by l.id desc) from (select * from public.chat_review_log where company_id = p_company order by id desc limit 300) l), '[]');
end $$;
-- the changed messages of a channel (ids only, no text), so the reviewer can find them
create or replace function public.chat_changed(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.chat_reviewer(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('post', p.id, 'channel', p.channel_id, 'kind', c.kind, 'name', case when c.kind in ('channel','group') then c.name end, 'by', p.user_id, 'at', p.at,
      'deleted_at', p.deleted_at, 'edited_at', p.edited_at) order by p.changed_at desc) from (select * from public.chat_posts where company_id = p_company and changed_at is not null order by changed_at desc limit 300) p
      join public.chat_channels c on c.id = p.channel_id), '[]');
end $$;

-- up the line: the direct manager, then the manager's manager — in copy of the direct manager, or alone if the company says so
create or replace function public.chat_up_people(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); m1 uuid; m2 uuid;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select manager_id into m1 from public.employees where id = me;
  select manager_id into m2 from public.employees where id = m1;
  return jsonb_build_object('rule', (select chat_skip_level from public.companies where id = p_company),
    'up', coalesce((select jsonb_agg(jsonb_build_object('level', x.l, 'name', e.full_name, 'name_en', e.full_name_en, 'job', e.job_title, 'can', m.user_id is not null) order by x.l)
      from (values (1, m1), (2, m2)) x(l, emp) join public.employees e on e.id = x.emp left join public.members m on m.company_id = p_company and m.employee_id = e.id and public.member_live(m.employee_id, m.role)), '[]'));
end $$;
create or replace function public.chat_up(p_company uuid, p_level int) returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); m1 uuid; m2 uuid; u1 uuid; u2 uuid; v uuid; nm text;
begin
  if not public.is_member(p_company) or me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select manager_id into m1 from public.employees where id = me;
  select manager_id into m2 from public.employees where id = m1;
  select m.user_id into u1 from public.members m where m.company_id = p_company and m.employee_id = m1 and public.member_live(m.employee_id, m.role) limit 1;
  select m.user_id into u2 from public.members m where m.company_id = p_company and m.employee_id = m2 and public.member_live(m.employee_id, m.role) limit 1;
  if p_level = 1 then
    if u1 is null then raise exception 'ليس لمديرك حساب في وعد'; end if;
    return public.chat_dm(p_company, u1);
  elsif p_level = 2 then
    if u2 is null then raise exception 'ليس لمدير مديرك حساب في وعد'; end if;
    if (select chat_skip_level from public.companies where id = p_company) = 'open' or u1 is null or u1 = u2 then return public.chat_dm(p_company, u2); end if;
    select full_name into nm from public.employees where id = me;
    select id into v from public.chat_channels where company_id = p_company and kind = 'group' and members @> array[(select auth.uid()), u1, u2] and cardinality(members) = 3 and name like 'رسالة للإدارة%' and archived_at is null limit 1;
    if v is null then
      insert into public.chat_channels(company_id, kind, name, members, created_by) values (p_company, 'group', left('رسالة للإدارة — ' || coalesce(nm, ''), 60), array[(select auth.uid()), u1, u2], (select auth.uid())) returning id into v;
    end if;
    return v;
  end if;
  raise exception 'اختر المستوى';
end $$;

-- the company's export carries the company-wide channels only: one-to-one chats, groups, kept texts and the review trail stay out
do $$
declare d text := pg_get_functiondef('public.export_wall(text, uuid)'::regprocedure);
begin
  if position('if p_table in (''gov_eval_answers'',''gov_member_links'') then return ''false''; end if;' in d) = 0 then raise exception '0309: export_wall changed'; end if;
  execute replace(d, 'if p_table in (''gov_eval_answers'',''gov_member_links'') then return ''false''; end if;',
    'if p_table in (''gov_eval_answers'',''gov_member_links'',''chat_post_versions'',''chat_review_log'',''room_booking_private'') then return ''false''; end if;
  if p_table = ''chat_channels'' then return ''kind = ''''channel''''''; end if;
  if p_table in (''chat_posts'',''chat_reads'') then return ''channel_id in (select c.id from public.chat_channels c where c.kind = ''''channel'''')''; end if;
  if p_table = ''msg_tr'' then return ''(src <> ''''chat'''' or ref in (select p.id::text from public.chat_posts p join public.chat_channels c on c.id = p.channel_id where c.kind = ''''channel''''))''; end if;
  if p_table = ''corr_items'' then return ''conf = ''''normal''''''; end if;
  if p_table = ''corr_files'' then return ''item_id in (select x.id from public.corr_items x where x.conf = ''''normal'''')''; end if;');
end $$;

-- ================= 2. announcements and circulars =================
alter table public.company_announcements add column if not exists kind text not null default 'ann' check (kind in ('ann','circular'));
alter table public.company_announcements add column if not exists no text;
alter table public.company_announcements add column if not exists effective_on date;
alter table public.company_announcements add column if not exists requires_ack boolean not null default false;
alter table public.company_announcements add column if not exists dept_ids uuid[] not null default '{}';
alter table public.company_announcements add column if not exists branch_ids uuid[] not null default '{}';
alter table public.company_announcements add column if not exists roles text[] not null default '{}';
alter table public.company_announcements add column if not exists archived_at timestamptz;
alter table public.company_announcements add column if not exists updated_at timestamptz;
alter table public.company_announcements add column if not exists version int not null default 1;
alter table public.company_announcements add constraint company_announcements_roles_check check (roles <@ array['owner','admin','hr','finance','accountant','storekeeper','manager','employee']);
create unique index if not exists company_announcements_no on public.company_announcements(company_id, no) where no is not null;
alter table public.announcement_reads add column if not exists acked_at timestamptz;
-- every earlier wording of an announcement (an edit, or taking it down), kept
create table if not exists public.announcement_versions (
  id bigint generated always as identity primary key,
  announcement_id uuid not null references public.company_announcements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  version int not null, title text not null, body text not null, targets jsonb not null default '{}', what text not null check (what in ('edit','archive')),
  by_user uuid, at timestamptz not null default now()
);
create index if not exists announcement_versions_a on public.announcement_versions(announcement_id, id);
create index if not exists announcement_versions_company_id_fk on public.announcement_versions(company_id);
create table if not exists public.announcement_files (
  id uuid primary key default gen_random_uuid(),
  announcement_id uuid not null references public.company_announcements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 150), mime text not null default 'application/octet-stream',
  data text not null, size int not null default 0,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists announcement_files_a on public.announcement_files(announcement_id);
create index if not exists announcement_files_company_id_fk on public.announcement_files(company_id);

-- the announcements meant for me: every target that is set must match (departments, branches, roles); none set = everyone
create or replace function public.my_ann_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select a.id from public.members m join public.company_announcements a on a.company_id = m.company_id
    left join public.employees e on e.id = m.employee_id
   where m.user_id = (select auth.uid()) and public.member_live(m.employee_id, m.role) and a.archived_at is null
     and ((a.department_id is null and cardinality(a.dept_ids) = 0) or e.department_id = a.department_id or e.department_id = any(a.dept_ids))
     and (cardinality(a.branch_ids) = 0 or e.branch_id = any(a.branch_ids) or m.branch_id = any(a.branch_ids) or m.branches && a.branch_ids)
     and (cardinality(a.roles) = 0 or m.role = any(a.roles) or m.extra_roles && a.roles) $$;
-- top management (0305: owner, admin and the people the owner adds) publishes too
create or replace function public.exec_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.chat_is_exec(m.company_id) $$;
drop policy if exists ca_read on public.company_announcements;
create policy ca_read on public.company_announcements for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or id in (select public.my_ann_ids())
  or company_id in (select public.exec_cos()));
drop policy if exists ca_exec on public.company_announcements;
create policy ca_exec on public.company_announcements for all using (company_id in (select public.exec_cos())) with check (company_id in (select public.exec_cos()));
revoke delete on public.company_announcements from authenticated;
drop policy if exists ar_own on public.announcement_reads;
create policy ar_own on public.announcement_reads for select using (user_id = (select auth.uid()) or company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.exec_cos()));
drop policy if exists ar_ins on public.announcement_reads;
create policy ar_ins on public.announcement_reads for insert with check (user_id = (select auth.uid()) and announcement_id in (select public.my_ann_ids()) and acked_at is null);
-- checks, numbers and the kept wording
create or replace function public.ann_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    raise exception 'الإعلان لا يُحذف: أوقفه ليختفي عن الموظفين ويبقى في السجل';
  end if;
  if exists(select 1 from unnest(new.dept_ids) d where not exists(select 1 from public.departments x where x.id = d and x.company_id = new.company_id))
     or exists(select 1 from unnest(new.branch_ids) b where not exists(select 1 from public.branches x where x.id = b and x.company_id = new.company_id)) then
    raise exception 'الإدارات والفروع من المنشأة نفسها'; end if;
  if new.kind = 'circular' then
    new.requires_ack := true;
    if new.effective_on is null then new.effective_on := public.riyadh_today(); end if;
  end if;
  if tg_op = 'INSERT' then
    new.version := 1; new.archived_at := null; new.updated_at := null;
    if new.kind = 'circular' then new.no := public.next_doc_no(new.company_id, 'CIR-' || to_char(public.riyadh_today(), 'YYYY')); else new.no := null; end if;
    return new;
  end if;
  if new.company_id is distinct from old.company_id or new.kind is distinct from old.kind or new.no is distinct from old.no or new.created_by is distinct from old.created_by then
    raise exception 'لا يتغير نوع الإعلان ولا رقمه'; end if;
  if old.archived_at is not null and new.archived_at is null then raise exception 'الإعلان الموقوف يبقى موقوفا: انشر إعلانا جديدا'; end if;
  if (new.title, new.body, new.dept_ids, new.branch_ids, new.roles, new.department_id, new.effective_on, new.requires_ack) is distinct from (old.title, old.body, old.dept_ids, old.branch_ids, old.roles, old.department_id, old.effective_on, old.requires_ack)
     or (new.archived_at is not null and old.archived_at is null) then
    insert into public.announcement_versions(announcement_id, company_id, version, title, body, targets, what, by_user)
    values (old.id, old.company_id, old.version, old.title, old.body, jsonb_build_object('department', old.department_id, 'depts', old.dept_ids, 'branches', old.branch_ids, 'roles', old.roles, 'effective_on', old.effective_on, 'ack', old.requires_ack),
            case when new.archived_at is not null and old.archived_at is null then 'archive' else 'edit' end, (select auth.uid()));
    if (new.title, new.body) is distinct from (old.title, old.body) then new.version := old.version + 1; new.updated_at := now(); else new.version := old.version; end if;
  end if;
  return new;
end $$;
revoke all on function public.ann_guard() from public, anon, authenticated;
drop trigger if exists ann_guard on public.company_announcements;
create trigger ann_guard before insert or update or delete on public.company_announcements for each row execute function public.ann_guard();
alter table public.announcement_versions enable row level security;   -- read through ann_status() by the publishers
revoke all on public.announcement_versions from anon, authenticated;
create trigger announcement_versions_keep before update or delete on public.announcement_versions for each row execute function public.chat_log_keep();
create or replace function public.ann_file_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.company_announcements a where a.id = new.announcement_id and a.company_id = new.company_id) then raise exception 'الإعلان غير موجود'; end if;
  new.size := (length(new.data) * 3 / 4)::int;
  if new.size > 5 * 1048576 then raise exception 'حجم الملف أكبر من 5 ميجابايت'; end if;
  return new;
end $$;
revoke all on function public.ann_file_guard() from public, anon, authenticated;
create trigger ann_file_guard before insert on public.announcement_files for each row execute function public.ann_file_guard();
alter table public.announcement_files enable row level security;
revoke all on public.announcement_files from anon, authenticated;
grant select on public.announcement_files to authenticated;
create policy announcement_files_r on public.announcement_files for select using (announcement_id in (select a.id from public.company_announcements a));
create or replace function public.ann_file_add(p_ann uuid, p_name text, p_mime text, p_data text) returns uuid language plpgsql security definer set search_path = public as $$
declare a public.company_announcements; v uuid;
begin
  select * into a from public.company_announcements where id = p_ann;
  if not found or not (public.has_role(a.company_id, array['owner','admin','hr']) or public.fin_can(a.company_id, 'hr_ann') or public.chat_is_exec(a.company_id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.archived_at is not null then raise exception 'الإعلان موقوف'; end if;
  insert into public.announcement_files(announcement_id, company_id, file_name, mime, data) values (a.id, a.company_id, left(coalesce(nullif(btrim(p_name), ''), 'file'), 150), coalesce(nullif(p_mime, ''), 'application/octet-stream'), p_data) returning id into v;
  return v;
end $$;
-- I have read it / I acknowledge it (an acknowledgement is kept with its time)
create or replace function public.ann_ack(p_id uuid, p_ack boolean) returns void language plpgsql security definer set search_path = public as $$
declare a public.company_announcements;
begin
  select * into a from public.company_announcements where id = p_id;
  if not found or p_id not in (select public.my_ann_ids()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.announcement_reads(announcement_id, company_id, user_id, acked_at) values (a.id, a.company_id, (select auth.uid()), case when p_ack then now() end)
  on conflict (announcement_id, user_id) do update set acked_at = coalesce(public.announcement_reads.acked_at, excluded.acked_at);
end $$;
-- who has read / acknowledged an announcement, and who of its audience has not yet (publishers only)
create or replace function public.ann_status(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a public.company_announcements;
begin
  select * into a from public.company_announcements where id = p_id;
  if not found or not (public.has_role(a.company_id, array['owner','admin','hr']) or public.fin_can(a.company_id, 'hr_ann') or public.chat_is_exec(a.company_id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with aud as (
      select m.user_id, coalesce(e.full_name, split_part(u.email::text, '@', 1)) nm, e.branch_id, e.department_id from public.members m join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id
       where m.company_id = a.company_id and public.member_live(m.employee_id, m.role)
         and ((a.department_id is null and cardinality(a.dept_ids) = 0) or e.department_id = a.department_id or e.department_id = any(a.dept_ids))
         and (cardinality(a.branch_ids) = 0 or e.branch_id = any(a.branch_ids) or m.branch_id = any(a.branch_ids) or m.branches && a.branch_ids)
         and (cardinality(a.roles) = 0 or m.role = any(a.roles) or m.extra_roles && a.roles))
    select jsonb_build_object('audience', (select count(*) from aud), 'read', (select count(*) from aud join public.announcement_reads r on r.user_id = aud.user_id and r.announcement_id = a.id),
      'acked', (select count(*) from aud join public.announcement_reads r on r.user_id = aud.user_id and r.announcement_id = a.id and r.acked_at is not null),
      'people', coalesce((select jsonb_agg(jsonb_build_object('name', aud.nm, 'read_at', r.read_at, 'acked_at', r.acked_at) order by r.acked_at nulls first, aud.nm) from aud left join public.announcement_reads r on r.user_id = aud.user_id and r.announcement_id = a.id), '[]'),
      'versions', coalesce((select jsonb_agg(jsonb_build_object('version', v.version, 'title', v.title, 'body', v.body, 'what', v.what, 'at', v.at) order by v.id) from public.announcement_versions v where v.announcement_id = a.id), '[]')));
end $$;
-- the push to the phone follows the same audience
do $b8$ begin perform public.b8_patch('public.push_due()'::regprocedure, array[
  'and (a.department_id is null or exists(select 1 from public.employees e where e.id = mine.employee_id and e.department_id = a.department_id))',
  'and a.id in (select public.my_ann_ids())',
  'select ''note:'' || n.id,',
  'select ''chm:'' || p.id, ''ذكرك زميل في المحادثة'', left(p.body, 120), ''#/chat?c='' || p.channel_id
        from public.chat_posts p join mine on mine.company_id = p.company_id
       where u.user_id = any(p.mentions) and p.at > since and p.deleted_at is null and p.channel_id in (select public.my_chat_ids())
      union all
      select ''note:'' || n.id,']); end $b8$;

-- ================= 3. correspondence: incoming and outgoing, general letters =================
alter table public.companies add column if not exists corr_signers uuid[] not null default '{}';   -- who may sign outgoing letters (besides the owner)
create table if not exists public.corr_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  direction text not null check (direction in ('in','out')),
  no text,                                    -- IN-2026-0001 / OUT-2026-0001, given when registered / issued
  date date not null default public.riyadh_today(),
  party text not null check (length(btrim(party)) between 2 and 200),   -- the other side (a ministry, a supplier, a person…)
  their_no text check (their_no is null or length(their_no) <= 60), their_date date,
  subject text not null check (length(btrim(subject)) between 2 and 300),
  body text check (body is null or length(body) <= 20000),     -- the letter's text (outgoing)
  conf text not null default 'normal' check (conf in ('normal','confidential','secret')),
  readers uuid[] not null default '{}',       -- who else reads a confidential item
  department_id uuid references public.departments(id) on delete set null,
  branch_id uuid references public.branches(id) on delete set null,
  assignee uuid,                             -- the person it is passed to (incoming)
  reply_due date,
  reply_to uuid references public.corr_items(id) on delete set null,
  status text not null default 'draft' check (status in ('draft','open','issued','closed','void')),
  signed_by uuid, signed_name text, signed_title text, signed_at timestamptz, sign_hash text,
  void_reason text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz
);
create unique index if not exists corr_items_no on public.corr_items(company_id, no) where no is not null;
create index if not exists corr_items_co on public.corr_items(company_id, date desc);
create index if not exists corr_items_reply_to_fk on public.corr_items(reply_to);
create index if not exists corr_items_department_id_fk on public.corr_items(department_id);
create index if not exists corr_items_branch_id_fk on public.corr_items(branch_id);
create table if not exists public.corr_files (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.corr_items(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 150), mime text not null default 'application/octet-stream',
  data text not null, size int not null default 0,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists corr_files_item on public.corr_files(item_id);
create index if not exists corr_files_company_id_fk on public.corr_files(company_id);
-- the desk of the administrative services: owner, admin, HR or the company-documents permission (as for visitors, 0165)
create or replace function public.adm_desk(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.visitor_desk(p_company), false) $$;
create or replace function public.adm_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.adm_desk(m.company_id) $$;
-- the items I may read: normal ones for the desk (within my branches), confidential ones for the owner, the writer, the assignee and the named readers
create or replace function public.my_corr_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select x.id from public.members m join public.corr_items x on x.company_id = m.company_id
   where m.user_id = (select auth.uid()) and public.member_live(m.employee_id, m.role) and public.aal_ok()
     and ((x.conf = 'normal' and public.adm_desk(x.company_id) and (x.branch_id is null or public.branch_ok(x.company_id, x.branch_id)))
          or x.created_by = (select auth.uid()) or x.assignee = (select auth.uid()) or (select auth.uid()) = any(x.readers)
          or (m.role = 'owner') or (x.conf = 'normal' and x.department_id is not null and exists(select 1 from public.departments d where d.id = x.department_id and d.head_id = m.employee_id))) $$;
alter table public.corr_items enable row level security;
alter table public.corr_files enable row level security;
revoke all on public.corr_items, public.corr_files from anon, authenticated;
grant select on public.corr_items, public.corr_files to authenticated;
create policy corr_items_r on public.corr_items for select using (id in (select public.my_corr_ids()));
create policy corr_files_r on public.corr_files for select using (item_id in (select public.my_corr_ids()));
-- correspondence is kept: an item is voided with a reason, never deleted (how long the law asks it to be kept is «للتحقق» with the
-- company's adviser; nothing in Waad erases it)
create or replace function public.corr_keep() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    raise exception 'المراسلات لا تُحذف: ألغِ المعاملة بسبب لتبقى في السجل';
  end if;
  return new;
end $$;
revoke all on function public.corr_keep() from public, anon, authenticated;
create trigger corr_keep before delete on public.corr_items for each row execute function public.corr_keep();
create trigger corr_keep before delete on public.corr_files for each row execute function public.corr_keep();
-- save an incoming item (registered at once with its number) or an outgoing draft
create or replace function public.corr_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; x public.corr_items; dir text := coalesce(p->>'direction', 'in'); rd uuid[];
begin
  if not public.adm_desk(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if nullif(p->>'branch', '') is not null and not (exists(select 1 from public.branches where id = (p->>'branch')::uuid and company_id = p_company) and public.branch_ok(p_company, (p->>'branch')::uuid)) then raise exception 'الفرع غير متاح'; end if;
  if nullif(p->>'department', '') is not null and not exists(select 1 from public.departments where id = (p->>'department')::uuid and company_id = p_company) then raise exception 'الإدارة غير موجودة'; end if;
  if nullif(p->>'assignee', '') is not null and not exists(select 1 from public.members where company_id = p_company and user_id = (p->>'assignee')::uuid) then raise exception 'المحال إليه ليس من المنشأة'; end if;
  if nullif(p->>'reply_to', '') is not null and not exists(select 1 from public.corr_items where id = (p->>'reply_to')::uuid and company_id = p_company) then raise exception 'المعاملة المرتبطة غير موجودة'; end if;
  rd := coalesce((select array_agg(distinct m.user_id) from public.members m where m.company_id = p_company and m.user_id::text in (select jsonb_array_elements_text(coalesce(p->'readers', '[]')))), '{}');
  if v is null then
    insert into public.corr_items(company_id, direction, no, date, party, their_no, their_date, subject, body, conf, readers, department_id, branch_id, assignee, reply_due, reply_to, status)
    values (p_company, dir, case when dir = 'in' then public.next_doc_no(p_company, 'IN-' || to_char(public.riyadh_today(), 'YYYY')) end, coalesce(nullif(p->>'date', '')::date, public.riyadh_today()),
      btrim(p->>'party'), nullif(btrim(coalesce(p->>'their_no', '')), ''), nullif(p->>'their_date', '')::date, btrim(p->>'subject'), nullif(p->>'body', ''), coalesce(nullif(p->>'conf', ''), 'normal'), rd,
      nullif(p->>'department', '')::uuid, nullif(p->>'branch', '')::uuid, nullif(p->>'assignee', '')::uuid, nullif(p->>'reply_due', '')::date, nullif(p->>'reply_to', '')::uuid, case when dir = 'in' then 'open' else 'draft' end)
    returning id into v;
  else
    select * into x from public.corr_items where id = v and company_id = p_company for update;
    if not found or v not in (select public.my_corr_ids()) then raise exception 'المعاملة غير موجودة' using errcode = 'P0002'; end if;
    if x.status in ('issued','void') then raise exception 'الخطاب الصادر لا يُعدّل: ألغه وأصدر غيره'; end if;
    update public.corr_items set party = btrim(p->>'party'), their_no = nullif(btrim(coalesce(p->>'their_no', '')), ''), their_date = nullif(p->>'their_date', '')::date, subject = btrim(p->>'subject'),
      body = nullif(p->>'body', ''), conf = coalesce(nullif(p->>'conf', ''), conf), readers = rd, department_id = nullif(p->>'department', '')::uuid, branch_id = nullif(p->>'branch', '')::uuid,
      assignee = nullif(p->>'assignee', '')::uuid, reply_due = nullif(p->>'reply_due', '')::date, reply_to = nullif(p->>'reply_to', '')::uuid, updated_at = now() where id = v;
  end if;
  return v;
end $$;
-- an outgoing letter is issued with the next outgoing number and the signer's in-system signature (not a certified digital signature)
create or replace function public.corr_issue(p_id uuid, p_name text) returns text language plpgsql security definer set search_path = public as $$
declare x public.corr_items; n text; t text;
begin
  select * into x from public.corr_items where id = p_id for update;
  if not found or x.direction <> 'out' or x.status <> 'draft' then raise exception 'المسودة غير موجودة'; end if;
  if not (public.has_role(x.company_id, array['owner']) or (public.is_member(x.company_id) and (select auth.uid()) = any(coalesce((select corr_signers from public.companies where id = x.company_id), '{}'::uuid[])))) then
    raise exception 'يوقّع الخطابات المالك أو من يفوضه' using errcode = '42501'; end if;
  if length(btrim(coalesce(x.body, ''))) < 5 then raise exception 'اكتب نص الخطاب'; end if;
  if length(btrim(coalesce(p_name, ''))) < 5 then raise exception 'اكتب اسمك الكامل للتوقيع'; end if;
  select coalesce(e.job_title, '') into t from public.members m left join public.employees e on e.id = m.employee_id where m.company_id = x.company_id and m.user_id = (select auth.uid());
  n := public.next_doc_no(x.company_id, 'OUT-' || to_char(public.riyadh_today(), 'YYYY'));
  update public.corr_items set no = n, date = public.riyadh_today(), status = 'issued', signed_by = (select auth.uid()), signed_name = left(btrim(p_name), 120), signed_title = nullif(t, ''), signed_at = now(),
    sign_hash = encode(sha256(convert_to(n || '|' || x.party || '|' || x.subject || '|' || x.body || '|' || (select auth.uid())::text || '|' || now()::text, 'UTF8')), 'hex') where id = x.id;
  if x.reply_to is not null then update public.corr_items set status = 'closed', updated_at = now() where id = x.reply_to and status = 'open'; end if;
  return n;
end $$;
create or replace function public.corr_signers_set(p_company uuid, p_users uuid[]) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner']);
  update public.companies set corr_signers = coalesce((select array_agg(distinct m.user_id) from public.members m where m.company_id = p_company and m.user_id = any(coalesce(p_users, '{}'))), '{}') where id = p_company;
end $$;
-- close an incoming item, or void an item with a reason (the number stays used)
create or replace function public.corr_step(p_id uuid, p_to text, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare x public.corr_items;
begin
  select * into x from public.corr_items where id = p_id for update;
  if not found or p_id not in (select public.my_corr_ids()) then raise exception 'المعاملة غير موجودة' using errcode = 'P0002'; end if;
  if p_to = 'closed' and x.status = 'open' then update public.corr_items set status = 'closed', updated_at = now() where id = x.id;
  elsif p_to = 'void' and x.status <> 'void' then
    if not public.adm_desk(x.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
    update public.corr_items set status = 'void', void_reason = left(btrim(p_note), 300), updated_at = now() where id = x.id;
  else raise exception 'خطوة غير متاحة'; end if;
end $$;
create or replace function public.corr_file_add(p_item uuid, p_name text, p_mime text, p_data text) returns uuid language plpgsql security definer set search_path = public as $$
declare x public.corr_items; v uuid; sz int := (length(coalesce(p_data, '')) * 3 / 4)::int;
begin
  select * into x from public.corr_items where id = p_item;
  if not found or p_item not in (select public.my_corr_ids()) or not public.adm_desk(x.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.status = 'void' then raise exception 'المعاملة ملغاة'; end if;
  if sz < 1 or sz > 5 * 1048576 then raise exception 'حجم الملف حتى 5 ميجابايت'; end if;
  insert into public.corr_files(item_id, company_id, file_name, mime, data, size) values (x.id, x.company_id, left(coalesce(nullif(btrim(p_name), ''), 'scan'), 150), coalesce(nullif(p_mime, ''), 'application/octet-stream'), p_data, sz) returning id into v;
  return v;
end $$;
-- the register page: paged, searched, with late items (incoming open past the reply date)
create or replace function public.corr_page(p_company uuid, p_q text default null, p_dir text default null, p_late boolean default false, p_from int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with r as (select x.* from public.corr_items x where x.company_id = p_company and x.id in (select public.my_corr_ids())
            and (p_dir is null or x.direction = p_dir) and (not coalesce(p_late, false) or (x.status = 'open' and x.reply_due < public.riyadh_today()))
            and (nullif(btrim(coalesce(p_q, '')), '') is null or x.no ilike '%' || btrim(p_q) || '%' or x.party ilike '%' || btrim(p_q) || '%' or x.subject ilike '%' || btrim(p_q) || '%' or x.their_no ilike '%' || btrim(p_q) || '%'))
    select jsonb_build_object('total', (select count(*) from r), 'late', (select count(*) from r where r.status = 'open' and r.reply_due < public.riyadh_today()),
      'rows', coalesce((select jsonb_agg(to_jsonb(z) - 'body' - 'sign_hash' order by z.date desc, z.created_at desc) from (select * from r order by date desc, created_at desc offset greatest(coalesce(p_from, 0), 0) limit 100) z), '[]')));
end $$;

-- ================= 4. administrative services =================
-- 4.1 company documents per branch, with the person responsible for renewing them
alter table public.company_documents add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.company_documents add column if not exists owner_emp uuid references public.employees(id) on delete set null;
create index if not exists company_documents_branch_id_fk on public.company_documents(branch_id);
create index if not exists company_documents_owner_emp_fk on public.company_documents(owner_emp);
create or replace function public.cdoc_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.branch_id is not null and not exists(select 1 from public.branches where id = new.branch_id and company_id = new.company_id) then raise exception 'الفرع لا يخص المنشأة'; end if;
  if new.owner_emp is not null and not exists(select 1 from public.employees where id = new.owner_emp and company_id = new.company_id) then raise exception 'المسؤول ليس من موظفي المنشأة'; end if;
  return new;
end $$;
revoke all on function public.cdoc_guard() from public, anon, authenticated;
drop trigger if exists cdoc_guard on public.company_documents;
create trigger cdoc_guard before insert or update of branch_id, owner_emp on public.company_documents for each row execute function public.cdoc_guard();
-- a member limited to some branches sees the documents of his branches and the company-wide ones
drop policy if exists branch_scope on public.company_documents;
create policy branch_scope on public.company_documents as restrictive for all using (branch_id is null or company_id in (select public.unscoped_cos()) or public.branch_ok(company_id, branch_id));
-- the documents I am responsible for that end within 60 days (the responsible person may not have the documents permission)
create or replace function public.cdoc_mine(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'title', d.title, 'title_en', d.title_en, 'doc_type', d.doc_type, 'doc_no', d.doc_no, 'expiry_date', d.expiry_date, 'branch', b.name) order by d.expiry_date), '[]')
    from public.company_documents d left join public.branches b on b.id = d.branch_id
   where d.company_id = p_company and public.is_member(p_company) and d.owner_emp = public.my_employee(p_company) and d.expiry_date is not null and d.expiry_date <= public.riyadh_today() + 60 $$;

-- 4.2 meeting rooms: repeated bookings, invited people, private meetings, rooms that need approval
alter table public.rooms add column if not exists needs_approval boolean not null default false;
alter table public.rooms add column if not exists branch_id uuid references public.branches(id) on delete set null;
create index if not exists rooms_branch_id_fk on public.rooms(branch_id);
alter table public.room_bookings drop constraint if exists room_bookings_status_check;
alter table public.room_bookings add constraint room_bookings_status_check check (status in ('booked','cancelled','pending','rejected'));
alter table public.room_bookings add column if not exists series_id uuid;
alter table public.room_bookings add column if not exists is_private boolean not null default false;
alter table public.room_bookings add column if not exists people uuid[] not null default '{}';       -- invited employees
alter table public.room_bookings add column if not exists decided_by uuid;
alter table public.room_bookings add column if not exists decided_at timestamptz;
alter table public.room_bookings add column if not exists decide_note text;
create index if not exists room_bookings_series on public.room_bookings(series_id) where series_id is not null;
create index if not exists room_bookings_people on public.room_bookings using gin(people);
-- the real title of a private meeting: the booker, the invited people and the owner only; everyone else sees «اجتماع خاص»
create table if not exists public.room_booking_private (
  booking_id uuid primary key references public.room_bookings(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null
);
create index if not exists room_booking_private_company_id_fk on public.room_booking_private(company_id);
create or replace function public.my_room_private() returns setof uuid language sql stable security definer set search_path = public as $$
  select b.id from public.members m join public.room_bookings b on b.company_id = m.company_id
   where m.user_id = (select auth.uid()) and public.member_live(m.employee_id, m.role) and b.is_private
     and (b.created_by = (select auth.uid()) or m.employee_id = any(b.people) or m.role = 'owner') $$;
alter table public.room_booking_private enable row level security;
revoke all on public.room_booking_private from anon, authenticated;
grant select on public.room_booking_private to authenticated;
create policy rbp_read on public.room_booking_private for select using (booking_id in (select public.my_room_private()));
-- book once or again every day / week (up to 52 times): all or nothing, no overlap with booked or waiting bookings
create or replace function public.room_book_x(p_room uuid, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.rooms; me uuid; f0 timestamp := (p->>'from')::timestamp; t0 timestamp := (p->>'to')::timestamp; n int := least(greatest(coalesce(nullif(p->>'count', '')::int, 1), 1), 52);
  step interval := case p->>'every' when 'day' then interval '1 day' when 'week' then interval '7 days' else null end; i int; sid uuid := gen_random_uuid(); v uuid; ids uuid[] := '{}';
  st text; priv boolean := coalesce((p->>'private')::boolean, false); ppl uuid[]; ttl text := btrim(coalesce(p->>'title', ''));
begin
  select * into r from public.rooms where id = p_room and active for update;
  if not found or not public.is_member(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(r.company_id);
  if length(ttl) < 2 then raise exception 'اكتب موضوع الاجتماع'; end if;
  if f0 is null or t0 is null or t0 <= f0 then raise exception 'وقت النهاية بعد وقت البداية' using errcode = '22023'; end if;
  if t0 - f0 > interval '12 hours' then raise exception 'الحجز حتى 12 ساعة' using errcode = '22023'; end if;
  if f0 < (now() at time zone 'Asia/Riyadh') - interval '15 minutes' then raise exception 'لا يُحجز وقت مضى' using errcode = '22023'; end if;
  if n > 1 and step is null then raise exception 'اختر التكرار يوميا أو أسبوعيا'; end if;
  ppl := coalesce((select array_agg(distinct e.id) from public.employees e where e.company_id = r.company_id and e.id::text in (select jsonb_array_elements_text(coalesce(p->'people', '[]')))), '{}');
  if r.capacity is not null and greatest(coalesce(nullif(p->>'attendees', '')::int, 1), cardinality(ppl) + 1) > r.capacity then raise exception 'عدد الحضور أكبر من سعة القاعة (%)', r.capacity using errcode = '22023'; end if;
  st := case when r.needs_approval and not public.adm_desk(r.company_id) then 'pending' else 'booked' end;
  for i in 0 .. n - 1 loop
    if exists(select 1 from public.room_bookings b where b.room_id = p_room and b.status in ('booked','pending') and b.starts_at < t0 + coalesce(step, interval '0') * i and b.ends_at > f0 + coalesce(step, interval '0') * i) then
      raise exception 'القاعة محجوزة في % ', to_char(f0 + coalesce(step, interval '0') * i, 'YYYY-MM-DD HH24:MI') using errcode = '23P01'; end if;
    insert into public.room_bookings(company_id, room_id, title, starts_at, ends_at, employee_id, attendees, status, series_id, is_private, people)
    values (r.company_id, p_room, case when priv then 'اجتماع خاص' else ttl end, f0 + coalesce(step, interval '0') * i, t0 + coalesce(step, interval '0') * i, me, nullif(p->>'attendees', '')::int, st, case when n > 1 then sid end, priv, ppl)
    returning id into v;
    if priv then insert into public.room_booking_private(booking_id, company_id, title) values (v, r.company_id, ttl); end if;
    ids := ids || v;
  end loop;
  return jsonb_build_object('ids', to_jsonb(ids), 'status', st, 'series', case when n > 1 then sid end);
end $$;
-- the desk approves or refuses a booking waiting for a room that needs approval (the whole series at once)
create or replace function public.room_decide(p_id uuid, p_ok boolean, p_note text) returns int language plpgsql security definer set search_path = public as $$
declare b public.room_bookings; n int;
begin
  select * into b from public.room_bookings where id = p_id;
  if not found or not public.adm_desk(b.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if b.status <> 'pending' then raise exception 'لا يوجد حجز بانتظار الاعتماد'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  update public.room_bookings set status = case when p_ok then 'booked' else 'rejected' end, decided_by = (select auth.uid()), decided_at = now(), decide_note = nullif(btrim(coalesce(p_note, '')), '')
   where status = 'pending' and (id = b.id or (b.series_id is not null and series_id = b.series_id));
  get diagnostics n = row_count;
  return n;
end $$;
-- cancel one booking or what is left of its series
create or replace function public.room_cancel_x(p_id uuid, p_series boolean) returns int language plpgsql security definer set search_path = public as $$
declare b public.room_bookings; n int;
begin
  select * into b from public.room_bookings where id = p_id;
  if not found then raise exception 'الحجز غير موجود' using errcode = 'P0002'; end if;
  if not (public.adm_desk(b.company_id) or b.created_by = (select auth.uid())) then raise exception 'يلغي الحجز صاحبه أو الخدمات الإدارية' using errcode = '42501'; end if;
  update public.room_bookings set status = 'cancelled' where status in ('booked','pending')
     and (id = b.id or (coalesce(p_series, false) and b.series_id is not null and series_id = b.series_id and starts_at >= b.starts_at));
  get diagnostics n = row_count;
  return n;
end $$;
-- a room that needs the desk's approval, and its branch
create or replace function public.room_opts_set(p_room uuid, p_needs boolean, p_branch uuid) returns void language plpgsql security definer set search_path = public as $$
declare r public.rooms;
begin
  select * into r from public.rooms where id = p_room for update;
  if not found or not public.adm_desk(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_branch is not null and not exists(select 1 from public.branches where id = p_branch and company_id = r.company_id) then raise exception 'الفرع غير موجود'; end if;
  update public.rooms set needs_approval = coalesce(p_needs, false), branch_id = p_branch where id = r.id;
end $$;
-- the meetings I am invited to (with the real title of a private one), for the home page and the calendar
create or replace function public.my_meetings(p_company uuid, p_from date, p_to date) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'room', r.name, 'title', coalesce(x.title, b.title), 'starts_at', b.starts_at, 'ends_at', b.ends_at, 'status', b.status, 'private', b.is_private,
      'by', (select full_name from public.employees where id = b.employee_id)) order by b.starts_at), '[]')
    from public.room_bookings b join public.rooms r on r.id = b.room_id left join public.room_booking_private x on x.booking_id = b.id
   where b.company_id = p_company and public.is_member(p_company) and b.status in ('booked','pending') and public.my_employee(p_company) = any(b.people)
     and b.starts_at >= coalesce(p_from, public.riyadh_today())::timestamp and b.starts_at < (coalesce(p_to, public.riyadh_today() + 30) + 1)::timestamp $$;

-- 4.3 visitors per branch, a policy on sets, the host told on arrival, a monthly report
alter table public.visitors add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.visitors add column if not exists kind text not null default 'business' check (kind in ('business','contractor','delivery','other'));
create index if not exists visitors_branch_id_fk on public.visitors(branch_id);
drop policy if exists vis_read on public.visitors;
create policy vis_read on public.visitors for select using ((company_id in (select public.adm_cos()) and (branch_id is null or company_id in (select public.unscoped_cos()) or public.branch_ok(company_id, branch_id)))
  or host_id in (select public.my_emp_ids()) or created_by = (select auth.uid()));
do $b8$ begin perform public.b8_patch('public.visitor_register(uuid, jsonb)'::regprocedure, array[
  'insert into public.visitors(company_id, name, phone, from_org, id_last4, purpose, host_id, expected_at, checked_in_at, badge, status)',
  'if nullif(p->>''branch'', '''') is not null and not (exists(select 1 from public.branches where id = (p->>''branch'')::uuid and company_id = p_company) and (public.branch_ok(p_company, (p->>''branch'')::uuid) or not public.visitor_desk(p_company))) then raise exception ''الفرع غير متاح''; end if;
  if coalesce(p->>''kind'', ''business'') not in (''business'',''contractor'',''delivery'',''other'') then raise exception ''نوع الزيارة غير معروف''; end if;
  insert into public.visitors(company_id, name, phone, from_org, id_last4, purpose, host_id, expected_at, checked_in_at, badge, status, branch_id, kind)',
  'case when walk then ''in'' else ''expected'' end) returning id into v;',
  'case when walk then ''in'' else ''expected'' end, coalesce(nullif(p->>''branch'', '''')::uuid, (select branch_id from public.employees where id = host)), coalesce(nullif(p->>''kind'', ''''), ''business'')) returning id into v;']); end $b8$;
do $b8$ begin perform public.b8_patch('public.visitor_move(uuid, text, text)'::regprocedure, array[
  'if not public.visitor_desk(x.company_id) then raise exception',
  'if not public.visitor_desk(x.company_id) or not (x.branch_id is null or public.branch_ok(x.company_id, x.branch_id)) then raise exception']); end $b8$;
-- my visitors who have just arrived (checked in within the last 4 hours), for the bell and the phone
create or replace function public.my_visitors_in(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name, 'org', v.from_org, 'at', v.checked_in_at, 'badge', v.badge) order by v.checked_in_at desc), '[]')
    from public.visitors v where v.company_id = p_company and public.is_member(p_company) and v.host_id = public.my_employee(p_company) and v.status = 'in' and v.checked_in_at > now() - interval '4 hours' $$;
-- the visitor list, paged on the server (the screen stopped at 300 before)
create or replace function public.visitor_page(p_company uuid, p_from date, p_to date, p_q text default null, p_offset int default 0) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with r as (select v.* from public.visitors v where v.company_id = p_company and v.created_at >= p_from::timestamptz and v.created_at < (p_to + 1)::timestamptz
             and (nullif(btrim(coalesce(p_q, '')), '') is null or v.name ilike '%' || btrim(p_q) || '%' or v.from_org ilike '%' || btrim(p_q) || '%' or v.badge ilike '%' || btrim(p_q) || '%'))
    select jsonb_build_object('total', (select count(*) from r), 'rows', coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select * from r order by created_at desc offset greatest(coalesce(p_offset, 0), 0) limit 200) z), '[]')));
end $$;
-- the monthly report: visits per day, kind, branch and host department, and the average stay
create or replace function public.visitor_report(p_company uuid, p_month date) returns jsonb language plpgsql stable security invoker set search_path = public as $$
declare f date := date_trunc('month', p_month)::date; t date := (date_trunc('month', p_month) + interval '1 month')::date;
begin
  if not public.adm_desk(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with r as (select v.*, e.department_id from public.visitors v left join public.employees e on e.id = v.host_id where v.company_id = p_company and v.status <> 'cancelled'
            and coalesce(v.checked_in_at, v.expected_at::timestamptz, v.created_at) >= f::timestamptz and coalesce(v.checked_in_at, v.expected_at::timestamptz, v.created_at) < t::timestamptz)
    select jsonb_build_object('month', to_char(f, 'YYYY-MM'), 'total', (select count(*) from r), 'came', (select count(*) from r where checked_in_at is not null), 'no_show', (select count(*) from r where status = 'expected'),
      'avg_minutes', (select round(avg(extract(epoch from checked_out_at - checked_in_at) / 60)) from r where checked_out_at is not null),
      'by_kind', (select coalesce(jsonb_object_agg(k, n), '{}') from (select kind k, count(*) n from r group by 1) x),
      'by_branch', (select coalesce(jsonb_agg(jsonb_build_object('branch', coalesce(b.name, '—'), 'n', x.n) order by x.n desc), '[]') from (select branch_id, count(*) n from r group by 1) x left join public.branches b on b.id = x.branch_id),
      'by_dept', (select coalesce(jsonb_agg(jsonb_build_object('dept', coalesce(d.name, '—'), 'n', x.n) order by x.n desc), '[]') from (select department_id, count(*) n from r group by 1) x left join public.departments d on d.id = x.department_id),
      'by_day', (select coalesce(jsonb_object_agg(dd, n), '{}') from (select to_char(coalesce(checked_in_at, created_at) at time zone 'Asia/Riyadh', 'YYYY-MM-DD') dd, count(*) n from r group by 1) x)));
end $$;
do $b8$ begin perform public.b8_patch('public.push_due()'::regprocedure, array[
  'select ''chm:'' || p.id,',
  'select ''vis:'' || v.id, ''وصل زائرك'', v.name || coalesce('' · '' || v.from_org, ''''), ''#/visitors''
        from public.visitors v join mine on mine.company_id = v.company_id
       where v.host_id = mine.employee_id and v.status = ''in'' and v.checked_in_at > since
      union all
      select ''chm:'' || p.id,']); end $b8$;

-- 4.4 service contracts: agreed service levels and periodic reviews of the provider
create table if not exists public.agreement_slas (
  id uuid primary key default gen_random_uuid(),
  agreement_id uuid not null references public.agreements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  metric text not null check (length(btrim(metric)) between 2 and 150),
  target text not null check (length(btrim(target)) between 1 and 100),
  penalty text check (penalty is null or length(penalty) <= 300),
  sort int not null default 0
);
create index if not exists agreement_slas_a on public.agreement_slas(agreement_id, sort);
create index if not exists agreement_slas_company_id_fk on public.agreement_slas(company_id);
create table if not exists public.agreement_reviews (
  id uuid primary key default gen_random_uuid(),
  agreement_id uuid not null references public.agreements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  period_from date not null, period_to date not null,
  scores jsonb not null default '{}',      -- criterion → 1..5
  sla_met jsonb not null default '{}',     -- sla id → true/false
  score numeric(4,2) not null,             -- the average of the scores
  decision text not null default 'continue' check (decision in ('continue','warn','penalty','end')),
  notes text check (notes is null or length(notes) <= 2000),
  by_user uuid default auth.uid(), by_name text, at timestamptz not null default now(),
  check (period_to >= period_from)
);
create index if not exists agreement_reviews_a on public.agreement_reviews(agreement_id, period_to desc);
create index if not exists agreement_reviews_company_id_fk on public.agreement_reviews(company_id);
alter table public.agreement_slas enable row level security;
alter table public.agreement_reviews enable row level security;
revoke all on public.agreement_slas, public.agreement_reviews from anon, authenticated;
grant select on public.agreement_slas, public.agreement_reviews to authenticated;
create policy agreement_slas_r on public.agreement_slas for select using (agreement_id in (select a.id from public.agreements a));
create policy agreement_reviews_r on public.agreement_reviews for select using (agreement_id in (select a.id from public.agreements a));
create or replace function public.agreement_can(p_agreement uuid) returns public.agreements language plpgsql stable security definer set search_path = public as $$
declare a public.agreements;
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or not public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return a;
end $$;
create or replace function public.agreement_sla_set(p_agreement uuid, p_rows jsonb) returns void language plpgsql security definer set search_path = public as $$
declare a public.agreements := public.agreement_can(p_agreement); x jsonb; i int := 0; keep uuid[] := '{}'; v uuid;
begin
  if jsonb_typeof(coalesce(p_rows, '[]')) <> 'array' or jsonb_array_length(coalesce(p_rows, '[]')) > 30 then raise exception 'حتى 30 مستوى خدمة'; end if;
  for x in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    i := i + 1; v := nullif(x->>'id', '')::uuid;
    if v is not null and exists(select 1 from public.agreement_slas where id = v and agreement_id = a.id) then
      update public.agreement_slas set metric = btrim(x->>'metric'), target = btrim(x->>'target'), penalty = nullif(btrim(coalesce(x->>'penalty', '')), ''), sort = i where id = v;
    else insert into public.agreement_slas(agreement_id, company_id, metric, target, penalty, sort) values (a.id, a.company_id, btrim(x->>'metric'), btrim(x->>'target'), nullif(btrim(coalesce(x->>'penalty', '')), ''), i) returning id into v; end if;
    keep := keep || v;
  end loop;
  -- a level that a review already judged stays (the review refers to it); an unused one may go
  delete from public.agreement_slas s where s.agreement_id = a.id and s.id <> all(keep) and not exists(select 1 from public.agreement_reviews r where r.agreement_id = a.id and r.sla_met ? s.id::text);
end $$;
create or replace function public.agreement_review_add(p_agreement uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare a public.agreements := public.agreement_can(p_agreement); k text; s numeric := 0; n int := 0; v uuid;
begin
  if nullif(p->>'from', '') is null or nullif(p->>'to', '') is null or (p->>'to')::date < (p->>'from')::date then raise exception 'حدد فترة التقييم'; end if;
  if (p->>'to')::date > public.riyadh_today() then raise exception 'تُقيَّم فترة مضت'; end if;
  for k in select jsonb_object_keys(coalesce(p->'scores', '{}')) loop
    if (p->'scores'->>k) !~ '^[1-5]$' then raise exception 'الدرجة من 1 إلى 5'; end if;
    s := s + (p->'scores'->>k)::int; n := n + 1;
  end loop;
  if n = 0 then raise exception 'قيّم معيارا واحدا على الأقل'; end if;
  if exists(select 1 from jsonb_object_keys(coalesce(p->'sla_met', '{}')) k2 where not exists(select 1 from public.agreement_slas x where x.id::text = k2 and x.agreement_id = a.id)) then raise exception 'مستوى خدمة غير موجود'; end if;
  insert into public.agreement_reviews(agreement_id, company_id, period_from, period_to, scores, sla_met, score, decision, notes, by_name)
  values (a.id, a.company_id, (p->>'from')::date, (p->>'to')::date, p->'scores', coalesce(p->'sla_met', '{}'), round(s / n, 2), coalesce(nullif(p->>'decision', ''), 'continue'), nullif(btrim(coalesce(p->>'notes', '')), ''),
          (select coalesce(e.full_name, split_part(u.email::text, '@', 1)) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = a.company_id left join public.employees e on e.id = m.employee_id where u.id = (select auth.uid())))
  returning id into v;
  return v;
end $$;
create trigger agreement_reviews_keep before update or delete on public.agreement_reviews for each row execute function public.chat_log_keep();
-- the providers' latest marks, and the contracts whose review is due (none in the last N days, the company's choice; 90 by default)
alter table public.companies add column if not exists provider_review_days int not null default 90 check (provider_review_days between 30 and 365);
create or replace function public.provider_reviews_due(p_company uuid) returns jsonb language plpgsql stable security invoker set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'no', a.no, 'title', a.title, 'party', p.name, 'last', r.period_to, 'score', r.score, 'slas', (select count(*) from public.agreement_slas s where s.agreement_id = a.id)) order by r.period_to nulls first)
    from public.agreements a join public.parties p on p.id = a.party_id
    left join lateral (select period_to, score from public.agreement_reviews x where x.agreement_id = a.id order by period_to desc limit 1) r on true
   where a.company_id = p_company and a.direction = 'purchase' and a.status = 'active' and (a.start_date is null or a.start_date <= public.riyadh_today())
     and (r.period_to is null or r.period_to < public.riyadh_today() - (select provider_review_days from public.companies where id = p_company))), '[]');
end $$;

-- 4.5 stationery and hospitality: an employee asks for items, the store issues them at cost (Dr 5390 / Cr 1300)
alter table public.items add column if not exists internal_use boolean not null default false;   -- offered to employees for internal requests
create table if not exists public.supply_reqs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  employee_id uuid references public.employees(id) on delete set null,
  department_id uuid references public.departments(id) on delete set null,
  requester uuid not null default auth.uid(),
  note text check (note is null or length(note) <= 300),
  status text not null default 'submitted' check (status in ('submitted','issued','rejected','cancelled')),
  warehouse_id uuid references public.warehouses(id) on delete set null,
  decided_by uuid, decided_at timestamptz, reason text, entry_id uuid references public.journal_entries(id),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists supply_reqs_co on public.supply_reqs(company_id, status, created_at desc);
create index if not exists supply_reqs_employee_id_fk on public.supply_reqs(employee_id);
create index if not exists supply_reqs_warehouse_id_fk on public.supply_reqs(warehouse_id);
create index if not exists supply_reqs_department_id_fk on public.supply_reqs(department_id);
create index if not exists supply_reqs_entry_id_fk on public.supply_reqs(entry_id);
create table if not exists public.supply_req_lines (
  id bigint generated always as identity primary key,
  req_id uuid not null references public.supply_reqs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id),
  qty numeric(12,3) not null check (qty > 0 and qty <= 10000),
  issued numeric(12,3) not null default 0, cost numeric(14,2) not null default 0
);
create index if not exists supply_req_lines_req on public.supply_req_lines(req_id);
create index if not exists supply_req_lines_item_id_fk on public.supply_req_lines(item_id);
create index if not exists supply_req_lines_company_id_fk on public.supply_req_lines(company_id);
alter table public.supply_reqs enable row level security;
alter table public.supply_req_lines enable row level security;
revoke all on public.supply_reqs, public.supply_req_lines from anon, authenticated;
grant select on public.supply_reqs, public.supply_req_lines to authenticated;
create policy supply_reqs_r on public.supply_reqs for select using (company_id in (select public.perm_cos('stock')) or requester = (select auth.uid()) or employee_id in (select public.my_emp_ids()));
create policy supply_req_lines_r on public.supply_req_lines for select using (req_id in (select r.id from public.supply_reqs r));
-- the catalogue an employee picks from: names and units only, never costs or quantities
create or replace function public.supply_catalog(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'name', i.name, 'name_en', i.name_en, 'unit', i.unit) order by i.name), '[]')
    from public.items i where i.company_id = p_company and public.is_member(p_company) and i.internal_use and i.type = 'stock' and coalesce(i.active, true) $$;
create or replace function public.supply_req_submit(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); v uuid; l jsonb; n int := 0;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(p->'lines') <> 'array' or jsonb_array_length(p->'lines') not between 1 and 30 then raise exception 'اختر صنفا واحدا على الأقل'; end if;
  insert into public.supply_reqs(company_id, no, employee_id, department_id, note)
  values (p_company, public.next_doc_no(p_company, 'SR'), me, (select department_id from public.employees where id = me), nullif(btrim(coalesce(p->>'note', '')), '')) returning id into v;
  for l in select * from jsonb_array_elements(p->'lines') loop
    if not exists(select 1 from public.items i where i.id = (l->>'item')::uuid and i.company_id = p_company and i.internal_use and i.type = 'stock') then raise exception 'الصنف غير متاح للطلب الداخلي'; end if;
    if coalesce((l->>'qty')::numeric, 0) <= 0 then raise exception 'أدخل الكمية'; end if;
    insert into public.supply_req_lines(req_id, company_id, item_id, qty) values (v, p_company, (l->>'item')::uuid, (l->>'qty')::numeric); n := n + 1;
  end loop;
  return v;
end $$;
-- the store issues (all or a part of each line) from one warehouse, or refuses with a reason; the requester may cancel while waiting
create or replace function public.supply_req_decide(p_id uuid, p_issue boolean, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare r public.supply_reqs; w uuid; l record; q numeric; v numeric; tot numeric := 0; aid uuid := gen_random_uuid(); jl jsonb := '[]'; br uuid; d date := public.riyadh_today();
begin
  select * into r from public.supply_reqs where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود' using errcode = 'P0002'; end if;
  if p_issue is null then      -- cancel by the requester
    if r.requester <> (select auth.uid()) then raise exception 'يلغي الطلب صاحبه' using errcode = '42501'; end if;
    if r.status <> 'submitted' then raise exception 'الطلب ليس بانتظار الصرف'; end if;
    update public.supply_reqs set status = 'cancelled', decided_at = now(), decided_by = (select auth.uid()) where id = r.id; return;
  end if;
  perform public.require_fin(r.company_id, 'stock');
  if r.status <> 'submitted' then raise exception 'الطلب ليس بانتظار الصرف'; end if;
  if r.requester = (select auth.uid()) and not public.has_role(r.company_id, array['owner']) then raise exception 'لا تصرف طلبك بنفسك' using errcode = '42501'; end if;
  if not p_issue then
    if length(btrim(coalesce(p->>'reason', ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    update public.supply_reqs set status = 'rejected', reason = left(btrim(p->>'reason'), 300), decided_by = (select auth.uid()), decided_at = now() where id = r.id; return;
  end if;
  w := public.wh_use(r.company_id, p->>'warehouse');
  if not public.branch_ok(r.company_id, (select branch_id from public.warehouses where id = w)) then raise exception 'المستودع ليس من فروعك' using errcode = '42501'; end if;
  br := (select branch_id from public.warehouses where id = w);
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
    values (r.company_id, '5390', 'مستلزمات مكتبية وضيافة مصروفة', 'Office supplies and hospitality used', 'exp', '5000', false) on conflict do nothing;
  for l in select x.*, i.name iname from public.supply_req_lines x join public.items i on i.id = x.item_id where x.req_id = r.id order by x.id loop
    q := coalesce((select (y->>'qty')::numeric from jsonb_array_elements(coalesce(p->'lines', '[]')) y where (y->>'line')::bigint = l.id), l.qty);
    if q < 0 or q > l.qty then raise exception 'الكمية المصروفة بين صفر والمطلوب'; end if;
    if q = 0 then continue; end if;
    if public.wh_qty(l.item_id, w) < q then raise exception 'الكمية أكبر من الرصيد المتوفر للصنف % (%)', l.iname, public.wh_qty(l.item_id, w); end if;
    v := public.stock_cost_out(l.item_id, w, q);
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
    values (r.company_id, l.item_id, w, d, -q, -v, 'adjust', aid, 'صرف داخلي ' || r.no);
    update public.supply_req_lines set issued = q, cost = v where id = l.id;
    tot := tot + v;
  end loop;
  if tot = 0 and not exists(select 1 from public.supply_req_lines where req_id = r.id and issued > 0) then raise exception 'لم يُصرف شيء'; end if;
  if tot > 0 then
    update public.supply_reqs set entry_id = public.post_journal(r.company_id, d, 'صرف داخلي ' || r.no, 'stock', aid,
      jsonb_build_array(jsonb_build_object('a', '5390', 'd', tot, 'br', br), jsonb_build_object('a', '1300', 'c', tot, 'br', br))) where id = r.id;
  end if;
  update public.supply_reqs set status = 'issued', warehouse_id = w, decided_by = (select auth.uid()), decided_at = now() where id = r.id;
end $$;

-- 4.6 physical security incidents (theft, trespass, damage…), per branch
create table if not exists public.sec_incidents (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  kind text not null check (kind in ('theft','trespass','damage','fire','lost','violence','other')),
  occurred_at timestamptz not null,
  branch_id uuid references public.branches(id) on delete set null,
  place text check (place is null or length(place) <= 200),
  description text not null check (length(btrim(description)) between 5 and 4000),
  persons text check (persons is null or length(persons) <= 1000),
  loss numeric(14,2) check (loss is null or loss >= 0),
  police_no text check (police_no is null or length(police_no) <= 60),
  action text check (action is null or length(action) <= 2000),
  status text not null default 'open' check (status in ('open','investigating','closed')),
  reported_by uuid not null default auth.uid(), closed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists sec_incidents_co on public.sec_incidents(company_id, occurred_at desc);
create index if not exists sec_incidents_branch_id_fk on public.sec_incidents(branch_id);
alter table public.sec_incidents enable row level security;
revoke all on public.sec_incidents from anon, authenticated;
grant select on public.sec_incidents to authenticated;
create policy sec_incidents_r on public.sec_incidents for select using ((company_id in (select public.adm_cos()) and (branch_id is null or company_id in (select public.unscoped_cos()) or public.branch_ok(company_id, branch_id)))
  or reported_by = (select auth.uid()));
create or replace function public.sec_report(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if nullif(p->>'branch', '') is not null and not exists(select 1 from public.branches where id = (p->>'branch')::uuid and company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if nullif(p->>'at', '') is null or (p->>'at')::timestamptz > now() + interval '5 minutes' then raise exception 'وقت الحادث لا يكون في المستقبل'; end if;
  insert into public.sec_incidents(company_id, no, kind, occurred_at, branch_id, place, description, persons, loss, police_no)
  values (p_company, public.next_doc_no(p_company, 'SEC'), coalesce(nullif(p->>'kind', ''), 'other'), (p->>'at')::timestamptz,
    coalesce(nullif(p->>'branch', '')::uuid, (select e.branch_id from public.employees e where e.id = public.my_employee(p_company))), nullif(btrim(coalesce(p->>'place', '')), ''), btrim(p->>'description'),
    nullif(btrim(coalesce(p->>'persons', '')), ''), nullif(p->>'loss', '')::numeric, nullif(btrim(coalesce(p->>'police_no', '')), '')) returning id into v;
  return v;
end $$;
create or replace function public.sec_step(p_id uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare x public.sec_incidents;
begin
  select * into x from public.sec_incidents where id = p_id for update;
  if not found or not public.adm_desk(x.company_id) or not (x.branch_id is null or public.branch_ok(x.company_id, x.branch_id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.status = 'closed' then raise exception 'البلاغ مغلق'; end if;
  if coalesce(p->>'status', x.status) not in ('open','investigating','closed') then raise exception 'حالة غير صحيحة'; end if;
  if p->>'status' = 'closed' and length(btrim(coalesce(p->>'action', x.action, ''))) < 3 then raise exception 'اكتب الإجراء المتخذ قبل الإغلاق'; end if;
  update public.sec_incidents set status = coalesce(nullif(p->>'status', ''), status), action = coalesce(nullif(btrim(coalesce(p->>'action', '')), ''), action),
    police_no = coalesce(nullif(btrim(coalesce(p->>'police_no', '')), ''), police_no), loss = coalesce(nullif(p->>'loss', '')::numeric, loss),
    closed_at = case when p->>'status' = 'closed' then now() end where id = x.id;
end $$;

-- 4.7 administrative service requests: a request form (0190) gets a team that carries it out, a time to finish and a closing note
alter table public.request_forms add column if not exists fulfil_users uuid[] not null default '{}';
alter table public.request_forms add column if not exists sla_hours int check (sla_hours is null or sla_hours between 1 and 2160);
create table if not exists public.svc_jobs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  request_id uuid not null unique references public.requests(id) on delete cascade,
  form_id uuid references public.request_forms(id) on delete set null,
  title text not null, team uuid[] not null,
  due_at timestamptz,
  status text not null default 'open' check (status in ('open','doing','done','cancelled')),
  taken_by uuid, taken_name text, taken_at timestamptz, done_at timestamptz, note text,
  created_at timestamptz not null default now()
);
create index if not exists svc_jobs_co on public.svc_jobs(company_id, status, due_at);
create index if not exists svc_jobs_form_id_fk on public.svc_jobs(form_id);
create index if not exists svc_jobs_team on public.svc_jobs using gin(team);
alter table public.svc_jobs enable row level security;
revoke all on public.svc_jobs from anon, authenticated;
grant select on public.svc_jobs to authenticated;
create policy svc_jobs_r on public.svc_jobs for select using (company_id in (select public.my_cos()) and ((select auth.uid()) = any(team) or company_id in (select public.adm_cos())
  or request_id in (select r.id from public.requests r where r.employee_id in (select public.my_emp_ids()))));
create or replace function public.svc_job_make() returns trigger language plpgsql security definer set search_path = public as $$
declare f public.request_forms;
begin
  if new.kind <> 'custom' or new.status <> 'approved' or old.status = 'approved' then return new; end if;
  select * into f from public.request_forms where id::text = new.payload->>'form' and company_id = new.company_id;
  if not found or cardinality(f.fulfil_users) = 0 then return new; end if;
  insert into public.svc_jobs(company_id, request_id, form_id, title, team, due_at) values (new.company_id, new.id, f.id, f.name, f.fulfil_users, case when f.sla_hours is not null then now() + make_interval(hours => f.sla_hours) end)
  on conflict (request_id) do nothing;
  return new;
end $$;
revoke all on function public.svc_job_make() from public, anon, authenticated;
drop trigger if exists svc_job_make on public.requests;
create trigger svc_job_make after update of status on public.requests for each row execute function public.svc_job_make();
-- the team's queue with the answers of each request
create or replace function public.svc_queue(p_company uuid, p_all boolean default false) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'title', j.title, 'status', j.status, 'due_at', j.due_at, 'late', j.status in ('open','doing') and j.due_at < now(), 'taken', j.taken_name, 'done_at', j.done_at, 'note', j.note,
      'created_at', j.created_at, 'who', e.full_name, 'emp_no', e.emp_no, 'answers', r.payload->'v', 'mine', e.id = public.my_employee(p_company), 'team', (select auth.uid()) = any(j.team)) order by (j.status in ('open','doing')) desc, j.due_at nulls last)
    from public.svc_jobs j join public.requests r on r.id = j.request_id left join public.employees e on e.id = r.employee_id
   where j.company_id = p_company and ((select auth.uid()) = any(j.team) or public.adm_desk(p_company) or r.employee_id = public.my_employee(p_company))
     and (coalesce(p_all, false) or j.status in ('open','doing') or j.done_at > now() - interval '30 days')), '[]');
end $$;
create or replace function public.svc_step(p_id uuid, p_to text, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare j public.svc_jobs;
begin
  select * into j from public.svc_jobs where id = p_id for update;
  if not found or not public.is_member(j.company_id) or not ((select auth.uid()) = any(j.team) or public.adm_desk(j.company_id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if j.status in ('done','cancelled') then raise exception 'الطلب منتهٍ'; end if;
  if p_to = 'doing' then update public.svc_jobs set status = 'doing', taken_by = (select auth.uid()), taken_at = now(),
      taken_name = (select coalesce(e.full_name, split_part(u.email::text, '@', 1)) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = j.company_id left join public.employees e on e.id = m.employee_id where u.id = (select auth.uid())) where id = j.id;
  elsif p_to in ('done','cancelled') then
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ما تم'; end if;
    update public.svc_jobs set status = p_to, done_at = now(), note = left(btrim(p_note), 1000), taken_by = coalesce(taken_by, (select auth.uid())), taken_at = coalesce(taken_at, now()) where id = j.id;
  else raise exception 'خطوة غير متاحة'; end if;
end $$;
-- only members of the company can be in a form's team
create or replace function public.request_form_team() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.fulfil_users := coalesce(array(select distinct m.user_id from public.members m where m.company_id = new.company_id and m.user_id = any(new.fulfil_users)), '{}');
  return new;
end $$;
revoke all on function public.request_form_team() from public, anon, authenticated;
drop trigger if exists request_form_team on public.request_forms;
create trigger request_form_team before insert or update of fulfil_users on public.request_forms for each row execute function public.request_form_team();

-- 4.8 vehicles handed over as custody: a record with the odometer and the condition, and a valid driving licence on file
create table if not exists public.vehicle_handovers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  vehicle_id uuid not null references public.vehicles(id) on delete cascade,
  employee_id uuid not null references public.employees(id),
  out_at timestamptz not null default now(), out_km int check (out_km is null or out_km >= 0), out_note text check (out_note is null or length(out_note) <= 1000),
  licence_no text, licence_expiry date,
  acked_at timestamptz,                   -- the employee acknowledges receiving it
  in_at timestamptz, in_km int check (in_km is null or in_km >= 0), in_note text check (in_note is null or length(in_note) <= 1000),
  by_user uuid default auth.uid(), in_by uuid
);
create index if not exists vehicle_handovers_v on public.vehicle_handovers(vehicle_id, out_at desc);
create index if not exists vehicle_handovers_employee_id_fk on public.vehicle_handovers(employee_id);
create index if not exists vehicle_handovers_company_id_fk on public.vehicle_handovers(company_id);
create unique index if not exists vehicle_handovers_one_out on public.vehicle_handovers(vehicle_id) where in_at is null;
alter table public.vehicle_files add column if not exists handover_id uuid references public.vehicle_handovers(id) on delete set null;
create index if not exists vehicle_files_handover_id_fk on public.vehicle_files(handover_id);
alter table public.vehicle_handovers enable row level security;
revoke all on public.vehicle_handovers from anon, authenticated;
grant select on public.vehicle_handovers to authenticated;
create policy vehicle_handovers_r on public.vehicle_handovers for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_cdocs')) or employee_id in (select public.my_emp_ids()));
-- the driver's licence: the latest «driving» document of the employee
create or replace function public.driver_licence(p_emp uuid) returns public.employee_documents language sql stable security definer set search_path = public as $$
  select * from public.employee_documents where employee_id = p_emp and doc_type = 'driving' order by expiry_date desc nulls last, created_at desc limit 1 $$;
create or replace function public.vehicle_out(p_vehicle uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v public.vehicles; e public.employees; d public.employee_documents; h uuid;
begin
  select * into v from public.vehicles where id = p_vehicle for update;
  if not found or not (public.has_role(v.company_id, array['owner','admin','hr','finance']) or public.fin_can(v.company_id, 'hr_cdocs')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from public.vehicle_handovers where vehicle_id = v.id and in_at is null) then raise exception 'السيارة مسلّمة لموظف: استلمها أولا'; end if;
  select * into e from public.employees where id = (p->>'employee')::uuid and company_id = v.company_id and (end_date is null or end_date >= public.riyadh_today());
  if not found then raise exception 'الموظف غير موجود'; end if;
  d := public.driver_licence(e.id);
  if d.id is null then raise exception 'لا توجد رخصة قيادة في مستندات الموظف: أضفها أولا'; end if;
  if d.expiry_date is null or d.expiry_date < public.riyadh_today() then raise exception 'رخصة قيادة الموظف منتهية (%): لا تُسلَّم السيارة', coalesce(to_char(d.expiry_date, 'YYYY-MM-DD'), 'بلا تاريخ'); end if;
  if nullif(p->>'km', '') is not null and v.odometer is not null and (p->>'km')::int < v.odometer then raise exception 'قراءة العداد أقل من آخر قراءة (%)', v.odometer; end if;
  insert into public.vehicle_handovers(company_id, vehicle_id, employee_id, out_km, out_note, licence_no, licence_expiry)
  values (v.company_id, v.id, e.id, nullif(p->>'km', '')::int, nullif(btrim(coalesce(p->>'note', '')), ''), d.doc_no, d.expiry_date) returning id into h;
  update public.vehicles set driver_id = e.id, odometer = greatest(coalesce(odometer, 0), coalesce(nullif(p->>'km', '')::int, odometer, 0)) where id = v.id;
  return h;
end $$;
create or replace function public.vehicle_in(p_handover uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare h public.vehicle_handovers;
begin
  select * into h from public.vehicle_handovers where id = p_handover for update;
  if not found or h.in_at is not null then raise exception 'التسليم غير موجود أو مستلم'; end if;
  if not (public.has_role(h.company_id, array['owner','admin','hr','finance']) or public.fin_can(h.company_id, 'hr_cdocs')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if nullif(p->>'km', '') is not null and h.out_km is not null and (p->>'km')::int < h.out_km then raise exception 'قراءة العداد أقل من قراءة التسليم (%)', h.out_km; end if;
  update public.vehicle_handovers set in_at = now(), in_km = nullif(p->>'km', '')::int, in_note = nullif(btrim(coalesce(p->>'note', '')), ''), in_by = (select auth.uid()) where id = h.id;
  update public.vehicles set driver_id = null, odometer = greatest(coalesce(odometer, 0), coalesce(nullif(p->>'km', '')::int, 0)) where id = h.vehicle_id and driver_id = h.employee_id;
end $$;
create or replace function public.vehicle_ack(p_handover uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  update public.vehicle_handovers set acked_at = now() where id = p_handover and acked_at is null and in_at is null and employee_id in (select public.my_emp_ids());
  if not found then raise exception 'لا يوجد تسليم بانتظار إقرارك'; end if;
end $$;
-- a driver is assigned only with a valid licence on file, whichever screen assigns him
create or replace function public.vehicle_driver_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare d public.employee_documents;
begin
  if new.driver_id is null or (tg_op = 'UPDATE' and new.driver_id is not distinct from old.driver_id) then return new; end if;
  if not exists(select 1 from public.employees where id = new.driver_id and company_id = new.company_id) then return new; end if;   -- vehicle_guard answers that
  d := public.driver_licence(new.driver_id);
  if d.id is null or d.expiry_date is null or d.expiry_date < public.riyadh_today() then raise exception 'لا تُسند السيارة لسائق بلا رخصة قيادة سارية في مستنداته'; end if;
  return new;
end $$;
revoke all on function public.vehicle_driver_guard() from public, anon, authenticated;
drop trigger if exists vehicle_driver_guard on public.vehicles;
create trigger vehicle_driver_guard before insert or update of driver_id on public.vehicles for each row execute function public.vehicle_driver_guard();
-- vehicles whose driver has no valid licence today (also those handed over before the licence ran out)
create or replace function public.fleet_alerts(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.has_role(p_company, array['owner','admin','hr','finance']) or public.fin_can(p_company, 'hr_cdocs')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('vehicle', v.id, 'plate', v.plate, 'driver', e.full_name, 'expiry', (public.driver_licence(e.id)).expiry_date))
    from public.vehicles v join public.employees e on e.id = v.driver_id
   where v.company_id = p_company and v.active and coalesce((public.driver_licence(e.id)).expiry_date, '1900-01-01'::date) < public.riyadh_today() + 30), '[]');
end $$;

-- 4.9 fire safety inspections are kept as preventive maintenance plans (0164) built from ready templates in the screen (Labor Law
-- Art. 125 fire prevention and escape exits, Art. 142 first-aid cabinet, Art. 122 safety instructions: site/kb/labor_law.json); how often
-- to inspect is the company's choice. Nothing to add in the database.

-- ================= 5. projects =================
alter table public.projects add column if not exists department_id uuid references public.departments(id) on delete set null;
alter table public.projects add column if not exists scope_rag text check (scope_rag in ('green','amber','red'));
alter table public.projects add column if not exists scope_note text check (scope_note is null or length(scope_note) <= 500);
alter table public.projects add column if not exists work_days int[] check (work_days is null or (cardinality(work_days) between 1 and 7 and work_days <@ '{0,1,2,3,4,5,6}'));
alter table public.projects add column if not exists closed_at timestamptz;
alter table public.projects add column if not exists closed_by uuid;
alter table public.projects add column if not exists close_list jsonb not null default '{}';
alter table public.projects add column if not exists rd boolean not null default false;
alter table public.projects add column if not exists rd_dev_from date;
alter table public.projects add column if not exists rd_cwip uuid references public.cwip_projects(id) on delete set null;
create index if not exists projects_department_id_fk on public.projects(department_id);
create index if not exists projects_rd_cwip_fk on public.projects(rd_cwip);
create index if not exists projects_closed_cc on public.projects(cost_center_id) where closed_at is not null;
alter table public.companies add column if not exists proj_settings jsonb not null default '{}';    -- {amber, red, rd_cap}
create or replace function public.proj_settings_set(p_company uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
begin
  if not (public.has_role(p_company, array['owner','admin']) or public.fin_can(p_company, 'proj')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce((p->>'amber')::numeric, 5) not between 1 and 50 or coalesce((p->>'red')::numeric, 10) not between 2 and 90 or coalesce((p->>'amber')::numeric, 5) >= coalesce((p->>'red')::numeric, 10) then raise exception 'حد الأصفر أقل من حد الأحمر'; end if;
  if coalesce((p->>'rd_cap')::boolean, false) and not public.has_role(p_company, array['owner','admin']) then raise exception 'يفعّل الرسملة المالك أو مدير النظام' using errcode = '42501'; end if;
  update public.companies set proj_settings = jsonb_build_object('amber', coalesce((p->>'amber')::numeric, 5), 'red', coalesce((p->>'red')::numeric, 10), 'rd_cap', coalesce((p->>'rd_cap')::boolean, false)) where id = p_company;
end $$;
create or replace function public.projects_b8_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.department_id is not null and not exists(select 1 from public.departments where id = new.department_id and company_id = new.company_id) then raise exception 'الإدارة لا تخص المنشأة'; end if;
  if new.rd_cwip is not null and not exists(select 1 from public.cwip_projects where id = new.rd_cwip and company_id = new.company_id) then raise exception 'المشروع تحت التنفيذ لا يخص المنشأة'; end if;
  if tg_op = 'UPDATE' then
    -- the closing fields move through project_close / project_reopen only
    if (new.closed_at, new.closed_by, new.close_list) is distinct from (old.closed_at, old.closed_by, old.close_list) and coalesce(current_setting('waad.pclose', true), '') <> new.id::text then
      raise exception 'يُغلق المشروع من قائمة الإغلاق'; end if;
    if old.closed_at is not null and new.closed_at is not null and coalesce(current_setting('waad.pclose', true), '') <> new.id::text
       and (new.status, new.contract_value, new.cost_budget, new.billing) is distinct from (old.status, old.contract_value, old.cost_budget, old.billing) then
      raise exception 'المشروع مغلق: أعد فتحه أولا'; end if;
    if old.rd_dev_from is distinct from new.rd_dev_from and exists(select 1 from public.rd_caps c where c.project_id = new.id and c.reversed_by is null) then
      raise exception 'رُسملت تكاليف من مرحلة التطوير: اعكس الرسملة قبل تغيير تاريخها'; end if;
  elsif new.closed_at is not null or new.close_list <> '{}'::jsonb then raise exception 'يُغلق المشروع من قائمة الإغلاق';
  end if;
  return new;
end $$;
revoke all on function public.projects_b8_guard() from public, anon, authenticated;

-- 5.1 dependencies: finish-to-start (as before), start-to-start, finish-to-finish, start-to-finish, each with a lag in days (− = lead)
alter table public.project_tasks add column if not exists dep_links jsonb not null default '{}';    -- {task id: {"t": "SS", "lag": 2}}
create or replace function public.project_task_links_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if jsonb_typeof(new.dep_links) <> 'object' then raise exception 'صيغة الاعتماديات غير صحيحة'; end if;
  for k in select jsonb_object_keys(new.dep_links) loop
    if not (k = any(coalesce(new.depends_on, '{}')::text[])) then raise exception 'نوع الاعتمادية لمهمة سابقة مربوطة فقط'; end if;
    if coalesce(new.dep_links->k->>'t', 'FS') not in ('FS','SS','FF','SF') then raise exception 'نوع الاعتمادية: FS أو SS أو FF أو SF'; end if;
    if coalesce(new.dep_links->k->>'lag', '0') !~ '^-?[0-9]{1,3}$' then raise exception 'فترة الانتظار بالأيام من -999 إلى 999'; end if;
  end loop;
  return new;
end $$;
revoke all on function public.project_task_links_guard() from public, anon, authenticated;
drop trigger if exists project_task_links on public.project_tasks;
create trigger project_task_links before insert or update of dep_links, depends_on on public.project_tasks for each row execute function public.project_task_links_guard();
-- the company's holidays that count for a project's working days (company-wide ones; 0305 per-branch ones count when they cover every branch)
create or replace function public.project_holidays(p_project uuid, p_from date, p_to date) returns date[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(h.day order by h.day), '{}') from public.holidays h join public.projects p on p.id = p_project and p.company_id = h.company_id
   where (public.proj_can(p.company_id) or public.proj_mgr(p.id)) and h.day between p_from and least(p_to, p_from + 3660) and cardinality(coalesce(h.branch_ids, '{}')) = 0 $$;

-- 5.2 cost budget by line and cost type, compared with the books
create table if not exists public.project_budget_lines (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  cost_type text not null check (cost_type in ('material','labor','subcontract','equipment','overhead','other')),
  name text not null check (length(btrim(name)) between 2 and 150),
  amount numeric(14,2) not null check (amount >= 0),
  sort int not null default 0
);
create index if not exists project_budget_lines_p on public.project_budget_lines(project_id, sort);
create index if not exists project_budget_lines_company_id_fk on public.project_budget_lines(company_id);
alter table public.project_budget_lines enable row level security;
revoke all on public.project_budget_lines from anon, authenticated;
grant select on public.project_budget_lines to authenticated;
create policy project_budget_lines_r on public.project_budget_lines for select using (project_id in (select p.id from public.projects p));
-- which account is which cost type: the project accounts Waad posts to, anything else is «other» unless the company maps it
create table if not exists public.proj_cost_map (
  company_id uuid not null references public.companies(id) on delete cascade,
  account_code text not null, cost_type text not null check (cost_type in ('material','labor','subcontract','equipment','overhead','other')),
  primary key (company_id, account_code)
);
alter table public.proj_cost_map enable row level security;
revoke all on public.proj_cost_map from anon, authenticated;
grant select on public.proj_cost_map to authenticated;
create policy proj_cost_map_r on public.proj_cost_map for select using (company_id in (select public.my_cos()));
create or replace function public.proj_cost_type(p_company uuid, p_account text) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select cost_type from public.proj_cost_map where company_id = p_company and account_code = p_account),
    case p_account when '5120' then 'material' when '5200' then 'labor' when '5400' then 'subcontract' when '5250' then 'equipment' else 'other' end) $$;
create or replace function public.project_budget_set(p_project uuid, p_lines jsonb, p_map jsonb default null) returns numeric language plpgsql security definer set search_path = public as $$
declare p public.projects; x jsonb; i int := 0; tot numeric; k text;
begin
  select * into p from public.projects where id = p_project for update;
  if not found or not (public.proj_can(p.company_id) or public.proj_mgr(p.id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if jsonb_typeof(coalesce(p_lines, '[]')) <> 'array' or jsonb_array_length(coalesce(p_lines, '[]')) > 200 then raise exception 'حتى 200 بند'; end if;
  delete from public.project_budget_lines where project_id = p.id;
  for x in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    i := i + 1;
    insert into public.project_budget_lines(company_id, project_id, cost_type, name, amount, sort) values (p.company_id, p.id, x->>'type', btrim(x->>'name'), round((x->>'amount')::numeric, 2), i);
  end loop;
  if p_map is not null and public.proj_can(p.company_id) then
    for k in select jsonb_object_keys(p_map) loop
      if not exists(select 1 from public.accounts where company_id = p.company_id and code = k and type = 'exp') then raise exception 'الحساب % ليس حساب مصروف', k; end if;
      insert into public.proj_cost_map(company_id, account_code, cost_type) values (p.company_id, k, p_map->>k) on conflict (company_id, account_code) do update set cost_type = excluded.cost_type;
    end loop;
  end if;
  select sum(amount) into tot from public.project_budget_lines where project_id = p.id;
  -- the project's cost budget becomes the total of its lines once it has lines (a project without lines keeps its single figure)
  if tot is not null then update public.projects set cost_budget = tot where id = p.id; end if;
  return tot;
end $$;
-- budget and actual per cost type: the actual is what the books hold on the project's cost centre, plus approved hours not yet posted
create or replace function public.project_budget_vs(p_project uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.projects; un numeric;
begin
  select * into p from public.projects where id = p_project;
  if not found or not (public.proj_can(p.company_id) or public.proj_mgr(p.id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(sum(t.hours * public.emp_hour_cost(t.employee_id, t.work_date)), 0) into un from public.timesheets t where t.project_id = p.id and t.status = 'approved' and t.cost_entry is null;
  return (with act as (select public.proj_cost_type(p.company_id, l.account_code) ty, l.account_code, sum(l.debit - l.credit) amt from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code and a.type = 'exp'
                        where l.company_id = p.company_id and l.cost_center_id = p.cost_center_id group by 1, 2),
               bud as (select cost_type ty, sum(amount) amt from public.project_budget_lines where project_id = p.id group by 1),
               tys as (select ty from act union select ty from bud union select 'labor' where un > 0)
    select jsonb_build_object('budget', (select coalesce(sum(amt), 0) from bud), 'cost_budget', p.cost_budget,
      'actual', (select coalesce(sum(amt), 0) from act) + round(un, 2), 'unposted_labor', round(un, 2),
      'types', coalesce((select jsonb_agg(jsonb_build_object('type', tys.ty, 'budget', coalesce(b.amt, 0), 'actual', coalesce((select sum(amt) from act where act.ty = tys.ty), 0) + case when tys.ty = 'labor' then round(un, 2) else 0 end,
          'accounts', coalesce((select jsonb_agg(jsonb_build_object('code', act.account_code, 'amount', act.amt)) from act where act.ty = tys.ty), '[]')) order by tys.ty) from tys left join bud b on b.ty = tys.ty), '[]'),
      'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'type', l.cost_type, 'name', l.name, 'amount', l.amount) order by l.sort) from public.project_budget_lines l where l.project_id = p.id), '[]')));
end $$;

-- 5.3 milestone billing for lump-sum contracts: an amount per milestone, invoiced once its completion is approved
alter table public.project_milestones add column if not exists bill_amount numeric(14,2) check (bill_amount is null or bill_amount >= 0);
alter table public.project_milestones add column if not exists bill_invoice_id uuid references public.sales_invoices(id) on delete set null;
create index if not exists project_milestones_bill_invoice_id_fk on public.project_milestones(bill_invoice_id);
create or replace function public.ms_bill_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare cv numeric; tot numeric;
begin
  if tg_op = 'UPDATE' and old.bill_invoice_id is not null and coalesce(current_setting('waad.msbill', true), '') <> old.id::text
     and (new.bill_amount is distinct from old.bill_amount or new.bill_invoice_id is distinct from old.bill_invoice_id)
     and exists(select 1 from public.sales_invoices where id = old.bill_invoice_id and status <> 'void') then
    raise exception 'فُوترت المرحلة: لا يتغير مبلغها حتى تُلغى فاتورتها'; end if;
  if tg_op = 'INSERT' and new.bill_invoice_id is not null then raise exception 'تُفوتر المرحلة من زر الفوترة'; end if;
  if tg_op = 'UPDATE' and new.bill_invoice_id is distinct from old.bill_invoice_id and coalesce(current_setting('waad.msbill', true), '') <> old.id::text then raise exception 'تُفوتر المرحلة من زر الفوترة'; end if;
  if new.bill_amount is not null then
    select contract_value into cv from public.projects where id = new.project_id;
    select coalesce(sum(bill_amount), 0) into tot from public.project_milestones where project_id = new.project_id and id <> new.id;
    if cv is not null and tot + new.bill_amount > cv + 0.005 then raise exception 'مبالغ فوترة المراحل (%) أكبر من قيمة العقد (%)', tot + new.bill_amount, cv; end if;
  end if;
  return new;
end $$;
revoke all on function public.ms_bill_guard() from public, anon, authenticated;
drop trigger if exists ms_bill_guard on public.project_milestones;
create trigger ms_bill_guard before insert or update on public.project_milestones for each row execute function public.ms_bill_guard();
create or replace function public.ms_bill(p_milestone uuid, p_date date) returns uuid language plpgsql security definer set search_path = public as $$
declare m public.project_milestones; p public.projects; itm uuid; vr numeric; iid uuid; done boolean;
begin
  select * into m from public.project_milestones where id = p_milestone for update;
  if not found then raise exception 'المرحلة غير موجودة'; end if;
  select * into p from public.projects where id = m.project_id;
  perform public.require_fin(p.company_id, 'sales');
  if p.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if p.billing <> 'fixed' then raise exception 'الفوترة بالمراحل للعقود المقطوعة'; end if;
  if p.party_id is null then raise exception 'حدّد عميل المشروع أولاً'; end if;
  if coalesce(m.bill_amount, 0) <= 0 then raise exception 'حدّد مبلغ فوترة المرحلة'; end if;
  if m.bill_invoice_id is not null and exists(select 1 from public.sales_invoices where id = m.bill_invoice_id and status <> 'void') then raise exception 'فُوترت هذه المرحلة'; end if;
  select case when exists(select 1 from public.project_tasks where milestone_id = m.id) then not exists(select 1 from public.project_tasks where milestone_id = m.id and status <> 'done') else m.progress = 100 end into done;
  if not done then raise exception 'تُفوتر المرحلة بعد اعتماد إنجازها (100%%)'; end if;
  if coalesce(p_date, public.riyadh_today()) > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  select case when nullif(btrim(coalesce(vat_no, '')), '') is null then 0 else 15 end into vr from public.companies where id = p.company_id;
  insert into public.items(company_id, code, name, type, unit) values (p.company_id, 'PRJ-MS', 'مراحل عقود المشاريع', 'service', 'مرحلة') on conflict (company_id, code) do nothing;
  select id into itm from public.items where company_id = p.company_id and code = 'PRJ-MS';
  iid := public.post_sales_invoice_wh(p.company_id, jsonb_build_object('party', p.party_id, 'date', coalesce(p_date, public.riyadh_today()),
           'lines', jsonb_build_array(jsonb_build_object('item', itm, 'qty', 1, 'price', m.bill_amount, 'vat', vr, 'description', p.no || ' — ' || m.name)),
           'cost_center', public.project_cc(p.id), 'note', 'مرحلة ' || m.name || ' — ' || p.no || ' ' || p.name));
  perform set_config('waad.msbill', m.id::text, true);
  update public.project_milestones set bill_invoice_id = iid where id = m.id;
  perform set_config('waad.msbill', '', true);
  return iid;
end $$;

-- 5.4 site safety per project; intellectual property per project
alter table public.safety_incidents add column if not exists project_id uuid references public.projects(id) on delete set null;
create index if not exists safety_incidents_project_id_fk on public.safety_incidents(project_id);
alter table public.legal_ip add column if not exists project_id uuid references public.projects(id) on delete set null;
create index if not exists legal_ip_project_id_fk on public.legal_ip(project_id);
create or replace function public.same_co_project() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.project_id is not null and not exists(select 1 from public.projects where id = new.project_id and company_id = new.company_id) then raise exception 'المشروع لا يخص المنشأة'; end if;
  return new;
end $$;
revoke all on function public.same_co_project() from public, anon, authenticated;
drop trigger if exists same_co_project on public.safety_incidents;
create trigger same_co_project before insert or update of project_id on public.safety_incidents for each row execute function public.same_co_project();
drop trigger if exists same_co_project on public.legal_ip;
create trigger same_co_project before insert or update of project_id on public.legal_ip for each row execute function public.same_co_project();
-- the project office sees its site's incidents without the injured person's name or treatment (HR keeps those), and the project's IP
create or replace function public.project_links(p_project uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.projects;
begin
  select * into p from public.projects where id = p_project;
  if not found or not (public.proj_can(p.company_id) or public.proj_mgr(p.id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'safety', coalesce((select jsonb_agg(jsonb_build_object('date', s.occurred_on, 'kind', s.kind, 'severity', s.severity, 'place', s.place, 'days_lost', s.days_lost, 'status', s.status, 'action', s.action) order by s.occurred_on desc)
                 from public.safety_incidents s where s.project_id = p.id), '[]'),
    'ip', coalesce((select jsonb_agg(jsonb_build_object('kind', i.kind, 'title', i.title, 'status', i.status, 'reg_no', i.reg_no, 'filing_no', i.filing_no, 'expires_on', i.expires_on) order by i.created_at)
                 from public.legal_ip i where i.project_id = p.id and i.company_id = p.company_id), '[]'));
end $$;
-- the project list for pickers outside the project office (HR's safety form, the legal IP register): numbers and names only
create or replace function public.proj_pick(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.proj_can(p_company) or public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp') or p_company in (select public.legal_dept_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'no', no, 'name', name) order by no desc) from public.projects where company_id = p_company and status <> 'cancelled'), '[]');
end $$;

-- 5.5 closing: a checklist (administrative and financial), lessons learned, and the project's cost centre locked
create table if not exists public.project_lessons (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  area text not null default 'other' check (area in ('scope','time','cost','quality','safety','procurement','people','customer','risk','other')),
  what text not null check (length(btrim(what)) between 5 and 2000),
  lesson text not null check (length(btrim(lesson)) between 5 and 2000),
  tags text check (tags is null or length(tags) <= 200),
  by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists project_lessons_p on public.project_lessons(project_id);
create index if not exists project_lessons_company on public.project_lessons(company_id, created_at desc);
alter table public.project_lessons enable row level security;
revoke all on public.project_lessons from anon, authenticated;
grant select on public.project_lessons to authenticated;
-- lessons are for every project office in the company (that is their point), and for the project's manager
create policy project_lessons_r on public.project_lessons for select using (company_id in (select public.perm_cos('proj')) or company_id in (select public.role_cos(array['owner','admin'])) or project_id in (select p.id from public.projects p));
create or replace function public.lesson_add(p_project uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid;
begin
  select * into pr from public.projects where id = p_project;
  if not found or not (public.proj_can(pr.company_id) or public.proj_mgr(pr.id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.project_lessons(company_id, project_id, area, what, lesson, tags, by_name)
  values (pr.company_id, pr.id, coalesce(nullif(p->>'area', ''), 'other'), btrim(p->>'what'), btrim(p->>'lesson'), nullif(btrim(coalesce(p->>'tags', '')), ''),
    (select coalesce(e.full_name, split_part(u.email::text, '@', 1)) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = pr.company_id left join public.employees e on e.id = m.employee_id where u.id = (select auth.uid())))
  returning id into v;
  return v;
end $$;
create or replace function public.lessons_search(p_company uuid, p_q text, p_area text default null) returns jsonb language plpgsql stable security invoker set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'project', p.no || ' ' || p.name, 'area', l.area, 'what', l.what, 'lesson', l.lesson, 'tags', l.tags, 'by', l.by_name, 'at', l.created_at) order by l.created_at desc)
    from (select * from public.project_lessons x where x.company_id = p_company and (p_area is null or x.area = p_area)
            and (nullif(btrim(coalesce(p_q, '')), '') is null or x.what ilike '%' || btrim(p_q) || '%' or x.lesson ilike '%' || btrim(p_q) || '%' or x.tags ilike '%' || btrim(p_q) || '%') order by x.created_at desc limit 200) l
    join public.projects p on p.id = l.project_id), '[]');
end $$;
-- the checks the books answer by themselves, and the ticks a person gives
create or replace function public.project_close_check(p_project uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.projects;
begin
  select * into p from public.projects where id = p_project;
  if not found or not (public.proj_can(p.company_id) or public.proj_mgr(p.id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'pending_hours', (select count(*) from public.timesheets where project_id = p.id and status = 'submitted'),
    'unposted_labor', (select count(*) from public.timesheets where project_id = p.id and status = 'approved' and cost_entry is null),
    'open_tasks', (select count(*) from public.project_tasks where project_id = p.id and status <> 'done'),
    'open_mr', (select count(*) from public.project_material_requests where project_id = p.id and status = 'requested'),
    'open_cos', (select count(*) from public.project_change_orders where project_id = p.id and status in ('draft','sent')),
    'unbilled_ms', (select count(*) from public.project_milestones m where m.project_id = p.id and coalesce(m.bill_amount, 0) > 0 and not exists(select 1 from public.sales_invoices i where i.id = m.bill_invoice_id and i.status <> 'void')),
    'open_snags', (select count(*) from public.project_snags where project_id = p.id and status <> 'closed'),
    'lessons', (select count(*) from public.project_lessons where project_id = p.id),
    'ticks', p.close_list, 'closed_at', p.closed_at);
end $$;
create or replace function public.project_close(p_project uuid, p_ticks jsonb) returns void language plpgsql security definer set search_path = public as $$
declare p public.projects; c jsonb; k text;
begin
  select * into p from public.projects where id = p_project for update;
  if not found or not public.proj_can(p.company_id) then raise exception 'يغلق المشروع مكتب المشاريع' using errcode = '42501'; end if;
  if p.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  c := public.project_close_check(p.id);
  if (c->>'pending_hours')::int > 0 then raise exception 'ساعات بانتظار الاعتماد'; end if;
  if (c->>'unposted_labor')::int > 0 then raise exception 'ساعات معتمدة لم تُرحَّل تكلفتها'; end if;
  if (c->>'open_mr')::int > 0 then raise exception 'طلبات مواد مفتوحة'; end if;
  if (c->>'open_cos')::int > 0 then raise exception 'أوامر تغيير لم يُبت فيها'; end if;
  if (c->>'lessons')::int = 0 then raise exception 'سجّل درسا مستفادا واحدا على الأقل'; end if;
  foreach k in array array['final_invoice','retention','subcontracts','custody','documents','handover'] loop
    if coalesce((p_ticks->k->>'done')::boolean, false) is not true then raise exception 'أكمل قائمة الإغلاق: %', k; end if;
  end loop;
  perform set_config('waad.pclose', p.id::text, true);
  update public.projects set status = 'done', closed_at = now(), closed_by = (select auth.uid()),
    close_list = (select jsonb_object_agg(key, jsonb_build_object('done', true, 'note', left(coalesce(value->>'note', ''), 300))) from jsonb_each(p_ticks) where key in ('final_invoice','retention','subcontracts','custody','documents','handover'))
   where id = p.id;
  perform set_config('waad.pclose', '', true);
  update public.cost_centers set active = false where id = p.cost_center_id;
end $$;
create or replace function public.project_reopen(p_project uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare p public.projects;
begin
  select * into p from public.projects where id = p_project for update;
  if not found or not public.has_role(p.company_id, array['owner','admin']) then raise exception 'يعيد فتح المشروع المالك أو مدير النظام' using errcode = '42501'; end if;
  if p.closed_at is null then raise exception 'المشروع غير مغلق'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب إعادة الفتح'; end if;
  perform set_config('waad.pclose', p.id::text, true);
  update public.projects set status = 'active', closed_at = null, closed_by = null,
    close_list = close_list || jsonb_build_object('reopened', jsonb_build_object('at', now(), 'by', (select auth.uid()), 'reason', left(btrim(p_reason), 300))) where id = p.id;
  perform set_config('waad.pclose', '', true);
  update public.cost_centers set active = true where id = p.cost_center_id;
end $$;
-- nothing new is posted on a closed project's cost centre after its closing day; reversals and voids (corrections) still go through
create or replace function public.closed_project_cc_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare j public.journal_entries; p public.projects;
begin
  if new.cost_center_id is null then return new; end if;
  select * into p from public.projects where cost_center_id = new.cost_center_id and closed_at is not null limit 1;
  if not found then return new; end if;
  select * into j from public.journal_entries where id = new.entry_id;
  if j.reverses is not null or j.source in ('reversal','void','closing') then return new; end if;
  raise exception 'المشروع % مغلق: لا يُقيَّد على مركز تكلفته (أعد فتحه أو اختر مركزا آخر)', p.no;
end $$;
revoke all on function public.closed_project_cc_guard() from public, anon, authenticated;
drop trigger if exists closed_project_cc_guard on public.journal_lines;
create trigger closed_project_cc_guard before insert on public.journal_lines for each row execute function public.closed_project_cc_guard();

-- 5.6 research and development: an R&D project, its research phase (an expense) and its development phase from a date the company sets;
-- moving development costs to an asset under development is the company's accounting decision («للتحقق» with its auditor), off by default
create table if not exists public.rd_caps (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  through date not null, amount numeric(14,2) not null check (amount > 0), lines jsonb not null,
  entry_id uuid references public.journal_entries(id), cwip_cost bigint,
  reversed_by uuid references public.journal_entries(id), reversed_at timestamptz,
  by_user uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists rd_caps_p on public.rd_caps(project_id, through);
create index if not exists rd_caps_company_id_fk on public.rd_caps(company_id);
create index if not exists rd_caps_entry_id_fk on public.rd_caps(entry_id);
create index if not exists rd_caps_reversed_by_fk on public.rd_caps(reversed_by);
alter table public.rd_caps enable row level security;
revoke all on public.rd_caps from anon, authenticated;
grant select on public.rd_caps to authenticated;
create policy rd_caps_r on public.rd_caps for select using (company_id in (select public.perm_cos('je')) or company_id in (select public.perm_cos('proj')) or company_id in (select public.role_cos(array['owner','admin'])));
drop trigger if exists projects_b8_guard on public.projects;
create trigger projects_b8_guard before insert or update on public.projects for each row execute function public.projects_b8_guard();
-- R&D spending by project and phase from the books (the cost centre), with what was moved to the asset
create or replace function public.rd_report(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.proj_can(p_company) or public.fin_can(p_company, 'reports')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'no', p.no, 'name', p.name, 'dev_from', p.rd_dev_from, 'status', p.status,
      'research', coalesce(x.res, 0), 'development', coalesce(x.dev, 0), 'capitalised', coalesce((select sum(amount) from public.rd_caps c where c.project_id = p.id and c.reversed_by is null), 0),
      'hours', coalesce((select sum(hours) from public.timesheets t where t.project_id = p.id and t.work_date between p_from and p_to), 0)) order by p.no)
    from public.projects p
    left join lateral (select sum(l.debit - l.credit) filter (where p.rd_dev_from is null or j.date < p.rd_dev_from) res, sum(l.debit - l.credit) filter (where p.rd_dev_from is not null and j.date >= p.rd_dev_from) dev
                         from public.journal_lines l join public.journal_entries j on j.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code and a.type = 'exp'
                        where l.company_id = p.company_id and l.cost_center_id = p.cost_center_id and j.date between p_from and p_to
                          and not exists(select 1 from public.rd_caps c where c.entry_id = j.id or c.reversed_by = j.id)) x on true
   where p.company_id = p_company and p.rd), '[]');
end $$;
-- move the development phase's costs (up to a date) from the expense accounts to the asset under development (1780) of the linked CWIP project
create or replace function public.rd_capitalise(p_project uuid, p_through date) returns uuid language plpgsql security definer set search_path = public as $$
declare p public.projects; cw public.cwip_projects; frm date; ls jsonb; tot numeric; jid uuid; cid bigint; v uuid; br uuid;
begin
  select * into p from public.projects where id = p_project for update;
  if not found then raise exception 'المشروع غير موجود'; end if;
  perform public.require_fin(p.company_id, 'je');
  if not coalesce(((select proj_settings from public.companies where id = p.company_id)->>'rd_cap')::boolean, false) then raise exception 'الرسملة غير مفعّلة في إعدادات المشاريع'; end if;
  if not p.rd or p.rd_dev_from is null then raise exception 'حدّد بداية مرحلة التطوير للمشروع البحثي'; end if;
  if p_through is null or p_through > public.riyadh_today() or p_through < p.rd_dev_from then raise exception 'التاريخ بين بداية التطوير واليوم'; end if;
  perform public.ensure_fingap_accounts(p.company_id);
  if p.rd_cwip is null then
    insert into public.cwip_projects(company_id, no, name, cost_center_id) values (p.company_id, public.next_doc_no(p.company_id, 'CW'), left('تطوير — ' || p.name, 120), p.cost_center_id) returning id into p.rd_cwip;
    update public.projects set rd_cwip = p.rd_cwip where id = p.id;
  end if;
  select * into cw from public.cwip_projects where id = p.rd_cwip;
  if cw.status <> 'open' then raise exception 'المشروع تحت التنفيذ مغلق'; end if;
  frm := greatest(p.rd_dev_from, coalesce((select max(through) + 1 from public.rd_caps where project_id = p.id and reversed_by is null), p.rd_dev_from));
  if frm > p_through then raise exception 'رُسملت التكاليف حتى %', frm - 1; end if;
  br := (select branch_id from public.cost_centers where id = p.cost_center_id);
  select jsonb_agg(jsonb_build_object('a', x.account_code, 'c', x.amt, 'cc', p.cost_center_id, 'br', br)), sum(x.amt) into ls, tot from (
    select l.account_code, round(sum(l.debit - l.credit), 2) amt from public.journal_lines l join public.journal_entries j on j.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code and a.type = 'exp'
     where l.company_id = p.company_id and l.cost_center_id = p.cost_center_id and j.date between frm and p_through
       and not exists(select 1 from public.rd_caps c where c.entry_id = j.id or c.reversed_by = j.id) group by 1 having round(sum(l.debit - l.credit), 2) > 0) x;
  if coalesce(tot, 0) <= 0 then raise exception 'لا توجد تكاليف تطوير في هذه الفترة'; end if;
  jid := public.post_journal(p.company_id, p_through, 'رسملة تكاليف التطوير ' || p.no || ' حتى ' || p_through, 'asset', null, ls || jsonb_build_array(jsonb_build_object('a', '1780', 'd', tot, 'br', br)));
  insert into public.cwip_costs(project_id, company_id, date, amount, memo, entry_id) values (cw.id, p.company_id, p_through, tot, 'تكاليف التطوير ' || p.no || ' من ' || frm || ' إلى ' || p_through, jid) returning id into cid;
  insert into public.rd_caps(company_id, project_id, through, amount, lines, entry_id, cwip_cost) values (p.company_id, p.id, p_through, tot, ls, jid, cid) returning id into v;
  return v;
end $$;
-- a correction is a reversing entry, never an edit (the latest capitalisation first)
create or replace function public.rd_cap_reverse(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare c public.rd_caps; p public.projects; jid uuid; br uuid;
begin
  select * into c from public.rd_caps where id = p_id for update;
  if not found or c.reversed_by is not null then raise exception 'الرسملة غير موجودة أو معكوسة'; end if;
  perform public.require_fin(c.company_id, 'je');
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب العكس'; end if;
  if exists(select 1 from public.rd_caps where project_id = c.project_id and reversed_by is null and through > c.through) then raise exception 'اعكس الرسملة الأحدث أولا'; end if;
  select * into p from public.projects where id = c.project_id;
  if (select status from public.cwip_projects where id = p.rd_cwip) <> 'open' then raise exception 'رُسمل الأصل: لا تُعكس تكاليفه من هنا'; end if;
  br := (select branch_id from public.cost_centers where id = p.cost_center_id);
  jid := public.post_journal(c.company_id, public.riyadh_today(), 'عكس رسملة التطوير ' || p.no || ' — ' || btrim(p_reason), 'asset', null,
    (select jsonb_agg(jsonb_build_object('a', x->>'a', 'd', (x->>'c')::numeric, 'cc', x->>'cc', 'br', x->>'br')) from jsonb_array_elements(c.lines) x) || jsonb_build_array(jsonb_build_object('a', '1780', 'c', c.amount, 'br', br)), c.entry_id);
  insert into public.cwip_costs(project_id, company_id, date, amount, memo, entry_id) values (p.rd_cwip, c.company_id, public.riyadh_today(), -c.amount, 'عكس: ' || btrim(p_reason), jid);
  update public.rd_caps set reversed_by = jid, reversed_at = now() where id = c.id;
end $$;

-- ================= 6. files, the read-only guard, the change log, grants =================
do $b8$ begin perform public.b8_patch('public.company_files_bytes(uuid)'::regprocedure, array[
  'union all select company_id, size from public.audit_evidence',
  'union all select company_id, size from public.audit_evidence
    union all select company_id, size from public.announcement_files   -- 0309
    union all select company_id, size from public.corr_files']); end $b8$;
do $$
declare t text;
begin
  foreach t in array array['chat_post_versions','chat_review_log','announcement_versions','announcement_files','corr_items','corr_files','room_booking_private','agreement_slas','agreement_reviews',
      'supply_reqs','supply_req_lines','sec_incidents','svc_jobs','vehicle_handovers','project_budget_lines','proj_cost_map','project_lessons','rd_caps'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
  -- the change log for the business records; never for the chat, whose kept texts are read only through chat_kept
  foreach t in array array['corr_items','agreement_slas','agreement_reviews','supply_reqs','sec_incidents','svc_jobs','vehicle_handovers','project_budget_lines','project_lessons','rd_caps','proj_cost_map'] loop
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;
-- announcements were not in the change log; their versions table is the record now (no trigger added to keep the texts out of it)
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('chat_post_edit','chat_post_delete','chat_channel_archive','chat_since','chat_mentions','chat_review_set','chat_kept','chat_review_trail','chat_changed',
      'chat_up_people','chat_up','ann_ack','ann_status','ann_file_add','corr_save','corr_issue','corr_signers_set','corr_step','corr_file_add','corr_page','cdoc_mine','room_book_x','room_opts_set','room_decide','room_cancel_x','my_meetings',
      'my_visitors_in','visitor_page','visitor_report','agreement_sla_set','agreement_review_add','provider_reviews_due','supply_catalog','supply_req_submit','supply_req_decide','sec_report','sec_step',
      'svc_queue','svc_step','vehicle_out','vehicle_in','vehicle_ack','fleet_alerts','proj_settings_set','project_holidays','project_budget_set','project_budget_vs','ms_bill','project_links','proj_pick',
      'lesson_add','lessons_search','project_close_check','project_close','project_reopen','rd_report','rd_capitalise','rd_cap_reverse',
      -- used inside row rules: a set or a yes/no about the caller only
      'my_ann_ids','exec_cos','chat_mgr_cos','adm_desk','adm_cos','my_corr_ids','my_room_private','chat_can_post','chat_reviewer') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('chat_keep','chat_log_keep','chat_post_in','ann_guard','ann_file_guard','corr_keep','cdoc_guard','svc_job_make','request_form_team',
      'projects_b8_guard','project_task_links_guard','vehicle_driver_guard','ms_bill_guard','same_co_project','closed_project_cc_guard','driver_licence','agreement_can','proj_cost_type') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
drop function public.b8_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
