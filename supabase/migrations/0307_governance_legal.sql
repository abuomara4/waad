-- 0307: governance, risk, audit and legal affairs — the consultant's «ناقصة» list (2026-12-21, batch b7).
-- Official sources opened for this file (nothing else is stated as law; every other limit is a company setting marked «للتحقق»):
--   * CMA Corporate Governance Regulations (cma.gov.sa, CorpGovReg.pdf, as amended 18 Jan 2023), for listed companies:
--     Art. 35/a/1 (minutes: discussions, place, date, start and end time, resolutions and votes, names of those present and their
--     reservations, signed by the meeting's chair, all members present and the secretary), 35/a/6 (drafts shown to members before signing),
--     73 (internal audit reports to the audit committee), 74 (plan approved by the audit committee), 75 (quarterly report with an assessment of
--     internal control, annual report against the plan, the six items of 75/c), 76 (keep audit reports and working papers),
--     81/2 (direct contact with an independent audit-committee member), 89 (register of disclosures of the board AND the executive management,
--     open to shareholders).
--   * Ministry of Commerce, model minutes of a board meeting (mc.gov.sa, guides/CompanyManagementJSC): the printed layout.
-- What it does:
--   1. Approved minutes are locked in the database for everyone (text, attendance, agenda, resolutions, votes, documents, deletion). A correction
--      is a new linked version; the approved version stays as it was. Members sign with their name, time, account or private link and the
--      SHA-256 of the exact text. This is an in-system signature: it is not a certified digital signature and Waad never says it is.
--   2. Board secretariat / legal team: once named, only they write; the owner reads; the system admin has no access (0287's rule for auditors).
--   3. Confidential cases and matters: a list of people per file; nobody else sees it, not even the owner or the system admin — in every
--      table, function, export and change log. The change log no longer stores or shows private links, individual evaluation answers, board
--      or legal records to people outside those teams.
--   4. The rest of the list: agenda items, results of resolutions, majority, invitations, board pack comments, member file, KPI library,
--      risk reference / actions, KRIs, supplier questionnaire link, controlled documents, checklists, calibration, quality KPIs, corrective
--      actions, direct whistleblowing route, evidence retention, reproducible samples, signed audit report, auditors' time, external findings,
--      committee report, executives' disclosures, hearing reminders, contract approval by the authority matrix, old-contract archive with text
--      search, shareholders and voting by shares, legal KPIs and budget.
-- Nothing is deleted. Approved minutes that existed before stay approved and become version 1.

create or replace function public.b7_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0307: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.b7_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 1. who writes, who reads =================
-- the secretariat: the people named (still members, second factor satisfied); until someone is named, the owner and the system admin
create or replace function public.gov_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id)
     and case when exists(select 1 from public.gov_team t join public.members x on x.company_id = t.company_id and x.user_id = t.user_id where t.company_id = m.company_id)
              then public.aal_ok() and exists(select 1 from public.gov_team t where t.company_id = m.company_id and t.user_id = m.user_id)
              else public.has_role(m.company_id, array['owner','admin']) end
$$;
create or replace function public.gov_read_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.gov_cos() union select public.role_cos(array['owner'])
$$;
create or replace function public.legal_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id)
     and case when exists(select 1 from public.legal_team t join public.members x on x.company_id = t.company_id and x.user_id = t.user_id where t.company_id = m.company_id)
              then public.aal_ok() and exists(select 1 from public.legal_team t where t.company_id = m.company_id and t.user_id = m.user_id)
              else public.has_role(m.company_id, array['owner','admin']) end
$$;
create or replace function public.legal_read_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.legal_cos() union select public.role_cos(array['owner'])
$$;
create or replace function public.legal_dept_read_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select c from public.legal_read_cos() c where public.tier_ok(c, 'riyada')
$$;
revoke all on function public.gov_cos(), public.gov_read_cos(), public.legal_cos(), public.legal_read_cos(), public.legal_dept_read_cos() from public, anon;
grant execute on function public.gov_cos(), public.gov_read_cos(), public.legal_cos(), public.legal_read_cos(), public.legal_dept_read_cos() to authenticated;
-- the owner names both teams (an admin who could name himself would undo the separation)
select public.b7_patch('public.gov_team_set(uuid, uuid, boolean)', array[
  'if not public.has_role(p_company, array[''owner'',''admin'']) then raise exception ''للمالك ومدير النظام فقط''', 'if not public.has_role(p_company, array[''owner'']) then raise exception ''يعيّن المالك أمانة المجلس''']);
select public.b7_patch('public.legal_team_set(uuid, uuid, boolean)', array[
  'if not public.has_role(p_company, array[''owner'',''admin'']) then raise exception ''للمالك ومدير النظام فقط''', 'if not public.has_role(p_company, array[''owner'']) then raise exception ''يعيّن المالك الفريق القانوني''']);
-- what the app needs to know about me
create or replace function public.team_access(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('gov_w', p_company in (select public.gov_cos()), 'gov_r', p_company in (select public.gov_read_cos()),
    'legal_w', p_company in (select public.legal_cos()), 'legal_r', p_company in (select public.legal_read_cos()), 'direct', p_company in (select public.wb_indep_cos()),
    'cases_named', exists(select 1 from public.grc_team t join public.members m on m.company_id = t.company_id and m.user_id = t.user_id where t.company_id = p_company and t.area = 'cases'));
end $$;
select public.b7_patch('public.app_start(uuid)', array[
  'begin v := public.solo_info(cid); exception when others then v := null; end; ctx := array_append(ctx, v);', 'begin v := public.solo_info(cid); exception when others then v := null; end; ctx := array_append(ctx, v);
  -- 24 which governance and legal records I write or read (0307)
  begin v := public.team_access(cid); exception when others then v := null; end; ctx := array_append(ctx, v);']);
revoke all on function public.team_access(uuid) from public, anon;
grant execute on function public.team_access(uuid) to authenticated;

-- readers of the board's records and of the legal records
do $$
declare t text;
begin
  foreach t in array array['gov_bodies','gov_members','gov_meetings','gov_resolutions','gov_evaluations','gov_rpt','gov_calendar','gov_calendar_done','gov_docs'] loop
    execute format('create policy %I on public.%I for select using (company_id in (select public.gov_read_cos()))', t || '_r7', t); end loop;
  foreach t in array array['legal_case_fees','legal_cases','legal_collections','legal_docs','legal_entities','legal_entity_events','legal_entity_people','legal_executions','legal_files','legal_hearings','legal_hold_notices','legal_holds','legal_ip',
                           'legal_matter_tasks','legal_matters','legal_notices','legal_obligations','legal_poa_uses','legal_poas','legal_requests','legal_templates','legal_time'] loop
    execute format('create policy %I on public.%I for select using (company_id in (select public.legal_dept_read_cos()))', t || '_r7', t); end loop;
end $$;
drop policy gov_disclosures_team on public.gov_disclosures;
create policy gov_disclosures_team on public.gov_disclosures for select using (company_id in (select public.gov_read_cos()));
drop policy gov_minute_acts_r on public.gov_minute_acts;
create policy gov_minute_acts_r on public.gov_minute_acts for select using (company_id in (select public.gov_read_cos()));
drop policy gov_votes_team on public.gov_votes;
create policy gov_votes_team on public.gov_votes for select using (company_id in (select public.gov_read_cos()));
-- individual evaluation answers: only the member's own; the secretariat gets the averages (gov_eval_results) from three answers up
drop policy gov_eval_answers_team on public.gov_eval_answers;
drop trigger if exists audit_gov_eval_answers on public.gov_eval_answers;
drop trigger if exists audit_gov_member_links on public.gov_member_links;
drop policy law_firm_requests_read on public.law_firm_requests;
create policy law_firm_requests_read on public.law_firm_requests for select using (company_id in (select public.legal_read_cos()));
do $$
declare f regprocedure;
begin
  -- read-only functions: the owner keeps reading
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('gov_alerts','gov_eval_results','gov_extra_alerts','gov_rpt_activity','grc_dashboard','finding_aging','risk_over_appetite','wb_stats','board_reports','policy_ack_stats','policy_history') loop
    execute replace(pg_get_functiondef(f), 'public.gov_cos()', 'public.gov_read_cos()'); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('legal_alerts','legal_calendar','legal_report','legal_labor_file','obligations_due','law_firms_list') loop
    execute replace(replace(pg_get_functiondef(f), 'public.legal_cos()', 'public.legal_read_cos()'), 'public.legal_dept_cos()', 'public.legal_dept_read_cos()'); end loop;
end $$;
select public.b7_patch('public.gov_eval_results(uuid)', array[
  '''questions'', (select jsonb_agg(', '''min'', 3, ''questions'', case when (select count(*) from public.gov_eval_answers where evaluation_id = ev.id) < 3 then ''[]''::jsonb else (select jsonb_agg(',
  'with ordinality as q(v, i)),', 'with ordinality as q(v, i)) end,',
  'where a.evaluation_id = ev.id and a.comment is not null)', 'where a.evaluation_id = ev.id and a.comment is not null and (select count(*) from public.gov_eval_answers z where z.evaluation_id = ev.id) >= 3)']);

-- ================= 2. confidential cases and matters =================
alter table public.legal_cases add column if not exists confidential boolean not null default false;
alter table public.legal_matters add column if not exists confidential boolean not null default false;
alter table public.legal_cases add column if not exists lawyer_user uuid;
create table public.legal_access (
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('case','matter')),
  ref_id uuid not null,
  user_id uuid not null,
  added_by uuid, added_by_name text, added_at timestamptz not null default now(),
  primary key (ref_id, user_id)
);
create index legal_access_co on public.legal_access(company_id);
create index legal_access_user on public.legal_access(user_id);
alter table public.legal_access enable row level security;
revoke all on public.legal_access from anon, authenticated;
grant select on public.legal_access to authenticated;

-- the files I may not know about: confidential ones I am not named on, and everything filed under them
create or replace function public.legal_hidden_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  with f as materialized (
    select x.id from (select c.id, c.company_id from public.legal_cases c where c.confidential union all select m.id, m.company_id from public.legal_matters m where m.confidential) x
     where x.company_id in (select public.my_cos()) and not exists(select 1 from public.legal_access a where a.ref_id = x.id and a.user_id = (select auth.uid())))
  select id from f
  union all select e.id from public.legal_executions e where e.case_id in (select id from f)
  union all select n.id from public.legal_notices n where n.case_id in (select id from f)
  union all select h.id from public.legal_holds h where h.case_id in (select id from f) or h.matter_id in (select id from f)
  union all select r.id from public.law_firm_requests r where r.case_id in (select id from f)
$$;
revoke all on function public.legal_hidden_ids() from public, anon;
grant execute on function public.legal_hidden_ids() to authenticated;
create policy legal_access_r on public.legal_access for select using (company_id in (select public.legal_read_cos()) and ref_id not in (select public.legal_hidden_ids()));

do $$
declare t text; c text; q text;
begin
  -- a wall is a RESTRICTIVE rule: it narrows every other rule of the table, for reading and writing
  for t, c in values ('legal_cases','id'), ('legal_matters','id'), ('legal_hearings','case_id'), ('legal_case_fees','case_id'), ('legal_executions','case_id'), ('legal_collections','execution_id'), ('legal_files','parent_id'),
                     ('legal_matter_tasks','matter_id'), ('legal_notices','case_id'), ('legal_time','case_id,matter_id'), ('legal_poa_uses','case_id,matter_id'), ('legal_holds','case_id,matter_id'), ('legal_hold_notices','hold_id'),
                     ('law_firm_requests','case_id'), ('law_firm_messages','request_id'), ('law_firm_files','request_id') loop
    select string_agg(format('(%I is null or %I not in (select public.legal_hidden_ids()))', x, x), ' and ') into q from unnest(string_to_array(c, ',')) x
     where exists(select 1 from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attname = x and not a.attisdropped);
    if t = 'legal_hold_notices' then q := '(' || q || ' or employee_id in (select public.my_emp_ids()))'; end if;   -- a custodian still reads his own notice
    execute format('create policy %I on public.%I as restrictive for all using (%s) with check (%s)', t || '_wall', t, q, q);
  end loop;
end $$;

create or replace function public.legal_wall_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare k text := case tg_table_name when 'legal_cases' then 'case' else 'matter' end; j jsonb := to_jsonb(new); u uuid;
begin
  if tg_when = 'BEFORE' then
    u := nullif(j->>'lawyer_user', '')::uuid;
    if u is not null and not exists(select 1 from public.members where company_id = new.company_id and user_id = u) then raise exception 'المستخدم ليس في منشأتك'; end if;
    if k = 'matter' and tg_op = 'INSERT' and j->>'kind' = 'investigation' then new.confidential := true; end if;   -- an internal investigation starts confidential
    return new;
  end if;
  if new.confidential then
    for u in select x from unnest(array[(select auth.uid()), nullif(j->>'lawyer_user', '')::uuid, nullif(j->>'owner_user', '')::uuid]) x where x is not null loop
      insert into public.legal_access(company_id, kind, ref_id, user_id, added_by, added_by_name)
      select new.company_id, k, new.id, u, (select auth.uid()), public.signer_name(new.company_id) where exists(select 1 from public.members where company_id = new.company_id and user_id = u)
      on conflict do nothing;
    end loop;
  end if;
  return null;
end $$;
create trigger ab_legal_wall before insert or update on public.legal_cases for each row execute function public.legal_wall_trg();
create trigger ab_legal_wall before insert or update on public.legal_matters for each row execute function public.legal_wall_trg();
create trigger zz_legal_wall after insert or update on public.legal_cases for each row execute function public.legal_wall_trg();
create trigger zz_legal_wall after insert or update on public.legal_matters for each row execute function public.legal_wall_trg();
-- investigations already open: confidential from today, open to the people who can work on them now (the legal team, else owner and admin)
insert into public.legal_access(company_id, kind, ref_id, user_id, added_by_name)
select m.company_id, 'matter', m.id, u.user_id, 'الترحيل 0307' from public.legal_matters m
  join lateral (select x.user_id from public.members x where x.company_id = m.company_id and (x.user_id = m.owner_user or exists(select 1 from public.legal_team t where t.company_id = m.company_id and t.user_id = x.user_id)
     or (x.role in ('owner','admin') and not exists(select 1 from public.legal_team t where t.company_id = m.company_id)))) u on true
 where m.kind = 'investigation' on conflict do nothing;
update public.legal_matters set confidential = true where kind = 'investigation' and not confidential;

-- someone on the file opens it to another person of the legal team (or removes one; someone must stay). If nobody named is left in the
-- company, the owner may name a member of the legal team — never read it himself by naming himself.
create or replace function public.legal_access_set(p_kind text, p_id uuid, p_user uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid; conf boolean; mine boolean; orphan boolean;
begin
  if p_kind = 'case' then select company_id, confidential into c, conf from public.legal_cases where id = p_id; else select company_id, confidential into c, conf from public.legal_matters where id = p_id; end if;
  mine := exists(select 1 from public.legal_access where ref_id = p_id and user_id = (select auth.uid())) and c in (select public.legal_dept_cos());
  orphan := not exists(select 1 from public.legal_access a join public.members m on m.company_id = a.company_id and m.user_id = a.user_id where a.ref_id = p_id);
  if c is null or not conf or not (mine or (orphan and p_on and public.has_role(c, array['owner']) and p_user <> (select auth.uid()))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_on then
    if not exists(select 1 from public.members where company_id = c and user_id = p_user) then raise exception 'المستخدم ليس في منشأتك'; end if;
    insert into public.legal_access(company_id, kind, ref_id, user_id, added_by, added_by_name) values (c, p_kind, p_id, p_user, (select auth.uid()), public.signer_name(c)) on conflict do nothing;
  else
    if not exists(select 1 from public.legal_access a join public.members m on m.company_id = a.company_id and m.user_id = a.user_id where a.ref_id = p_id and a.user_id <> p_user) then raise exception 'لا يبقى من يطلع على الملف: أضف شخصا آخر أولا'; end if;
    delete from public.legal_access where ref_id = p_id and user_id = p_user;
  end if;
end $$;
-- the owner sees only that such a file has nobody left (its number, never its title)
create or replace function public.legal_orphans(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner']) then raise exception 'للمالك فقط' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('kind', x.k, 'id', x.id, 'no', x.no)) from (select 'case' k, id, no from public.legal_cases where company_id = p_company and confidential
      union all select 'matter', id, no from public.legal_matters where company_id = p_company and confidential) x
     where not exists(select 1 from public.legal_access a join public.members m on m.company_id = a.company_id and m.user_id = a.user_id where a.ref_id = x.id)), '[]');
end $$;
revoke all on function public.legal_access_set(text, uuid, uuid, boolean), public.legal_orphans(uuid) from public, anon;
grant execute on function public.legal_access_set(text, uuid, uuid, boolean), public.legal_orphans(uuid) to authenticated;

-- the definer functions that gather legal records read them through these views, so the wall holds there too (closed to every role)
do $$
declare t text; c text; q text; f regprocedure; src text;
begin
  for t, c in values ('legal_cases','id'), ('legal_matters','id'), ('legal_hearings','case_id'), ('legal_case_fees','case_id'), ('legal_executions','case_id'), ('legal_collections','execution_id'),
                     ('legal_matter_tasks','matter_id'), ('legal_notices','case_id'), ('legal_time','case_id,matter_id'), ('legal_poa_uses','case_id,matter_id'), ('legal_holds','case_id,matter_id') loop
    select string_agg(format('(%I is null or %I not in (select public.legal_hidden_ids()))', x, x), ' and ') into q from unnest(string_to_array(c, ',')) x
     where exists(select 1 from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attname = x and not a.attisdropped);
    execute format('create view public.%I with (security_invoker = false) as select * from public.%I where %s', t || '_vis', t, q);
    execute format('revoke all on public.%I from public, anon, authenticated, service_role', t || '_vis');
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('legal_alerts','legal_calendar','legal_report','legal_labor_file','legal_conflict_check') loop
    src := regexp_replace(pg_get_functiondef(f), '(from|join) public\.(legal_cases|legal_matters|legal_hearings|legal_case_fees|legal_executions|legal_collections|legal_matter_tasks|legal_notices|legal_time|legal_poa_uses|legal_holds)\y', '\1 public.\2_vis', 'g');
    execute src;
  end loop;
  -- functions that act on one record: refused when it is behind the wall
  execute replace(pg_get_functiondef('public.law_side(uuid)'::regprocedure), 'r.company_id in (select public.legal_cos())', 'r.company_id in (select public.legal_read_cos()) and r.id not in (select public.legal_hidden_ids())');
  execute replace(pg_get_functiondef('public.law_unread(uuid)'::regprocedure), 'r.company_id in (select public.legal_cos())', 'r.company_id in (select public.legal_read_cos()) and r.id not in (select public.legal_hidden_ids())');
  execute replace(pg_get_functiondef('public.law_request_open(uuid,uuid,text,text,text,text,text,uuid,boolean,boolean)'::regprocedure), 'if p_case is not null and not exists(select 1 from public.legal_cases where id = p_case and company_id = p_company)',
    'if p_case is not null and (p_case in (select public.legal_hidden_ids()) or not exists(select 1 from public.legal_cases where id = p_case and company_id = p_company))');
end $$;
select public.b7_patch('public.legal_provision_set(uuid, text, numeric, date)', array[
  'if not found or c.company_id not in (select public.legal_cos())', 'if not found or c.id in (select public.legal_hidden_ids()) or c.company_id not in (select public.legal_cos() union select public.role_cos(array[''owner'']))',
  '''مخصص قضية '' || c.no || '': '' || c.title', '''مخصص قضية '' || c.no || case when c.confidential then '''' else '': '' || c.title end']);
select public.b7_patch('public.legal_link_guard()', array['return new;', 'if (j ? ''case_id'' and (j->>''case_id'')::uuid in (select public.legal_hidden_ids())) or (j ? ''matter_id'' and (j->>''matter_id'')::uuid in (select public.legal_hidden_ids())) then raise exception ''غير مصرح'' using errcode = ''42501''; end if;
  return new;']);
do $$
declare f regprocedure; nm text; v text;
begin
  for nm, v in values ('legal_collection_add', 'p_execution'), ('legal_execution_writeoff', 'p_execution'), ('law_request_message', 'p_request'), ('law_request_close', 'p_request'), ('legal_hold_release', 'p_hold') loop
    select p.oid::regprocedure into f from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = nm;
    execute regexp_replace(pg_get_functiondef(f), E'\nbegin\n', format(E'\nbegin\n  if %s in (select public.legal_hidden_ids()) then raise exception ''غير مصرح'' using errcode = ''42501''; end if;\n', v));
  end loop;
end $$;

-- ================= 3. the change log and the exports keep the same walls =================
-- secrets never enter the log (a private link, a key, a drawn signature)
select public.b7_patch('public.audit_trigger()', array[
  'r := to_jsonb(coalesce(new, old)) - ''logo'' - ''data'';', 'r := to_jsonb(coalesce(new, old)) - sec;',
  'declare r jsonb;', 'declare sec text[] := array[''logo'',''data'',''token'',''secret'',''key_hash'',''portal_token'',''accept_token'',''shop_key'',''chat_key'',''careers_token'',''wb_token'',''signature'',''text_body''];
  r jsonb;',
  '''old'', to_jsonb(old) - ''logo'' - ''data'', ''new'', to_jsonb(new) - ''logo'' - ''data''', '''old'', to_jsonb(old) - sec, ''new'', to_jsonb(new) - sec']);
create or replace function public.audit_area(p_entity text) returns text language sql immutable set search_path = public as $$
  select case when p_entity in ('gov_member_links','gov_eval_answers') or p_entity like 'wb\_%' then 'never'
              when p_entity in ('gov_team','legal_team') then null
              when p_entity like 'gov\_%' or p_entity in ('share_holders','share_moves') then 'gov'
              when p_entity like 'legal\_%' or p_entity like 'law\_firm%' then 'legal' end
$$;
-- the file an entry belongs to (its own id, or the case / matter / execution / request it is filed under)
create or replace function public.audit_ref(p_entity text, p_id text, p_data jsonb) returns text language sql immutable set search_path = public as $$
  select case when p_entity in ('legal_cases','legal_matters','legal_executions','legal_notices','legal_holds','law_firm_requests') then p_id
              else coalesce(d->>'case_id', d->>'matter_id', d->>'execution_id', d->>'parent_id', d->>'ref_id', d->>'hold_id', d->>'request_id', '') end
    from (select coalesce(p_data->'new', p_data) d) x
$$;
revoke all on function public.audit_area(text), public.audit_ref(text, text, jsonb) from public, anon;
grant execute on function public.audit_area(text), public.audit_ref(text, text, jsonb) to authenticated;
drop policy audit_read on public.audit_log;
create policy audit_read on public.audit_log for select using (company_id in (select public.role_cos(array['owner','admin'])) and public.audit_area(entity) is null);
create policy audit_read_gov on public.audit_log for select using (public.audit_area(entity) = 'gov' and company_id in (select public.gov_read_cos()));
create policy audit_read_legal on public.audit_log for select using (public.audit_area(entity) = 'legal' and company_id in (select public.legal_dept_read_cos())
  and public.audit_ref(entity, entity_id, data) not in (select h::text from public.legal_hidden_ids() h));
create or replace function public.audit_row_ok(p_company uuid, p_entity text, p_id text, p_data jsonb) returns boolean
language sql stable security definer set search_path = public as $$
  select case coalesce(public.audit_area(p_entity), '') when '' then true when 'never' then false
    when 'gov' then p_company in (select public.gov_read_cos())
    else p_company in (select public.legal_dept_read_cos()) and public.audit_ref(p_entity, p_id, p_data) not in (select h::text from public.legal_hidden_ids() h) end
$$;
revoke all on function public.audit_row_ok(uuid, text, text, jsonb) from public, anon, authenticated;
select public.b7_patch('public.field_changes_page(uuid, date, date, text, text, timestamptz, bigint, integer)', array[
  'where a.company_id = p_company and a.at >= p_from and a.at < p_to + 1', 'where a.company_id = p_company and a.at >= p_from and a.at < p_to + 1 and (public.audit_area(a.entity) is null or public.audit_row_ok(a.company_id, a.entity, a.entity_id, a.data))']);
select public.b7_patch('public.field_changes(uuid, date, date, text, text)', array[
  'where a.company_id = p_company and a.action = ''update''', 'where a.company_id = p_company and (public.audit_area(a.entity) is null or public.audit_row_ok(a.company_id, a.entity, a.entity_id, a.data)) and a.action = ''update''',
  'where a.company_id = p_company and a.action in (''insert'',''delete'')', 'where a.company_id = p_company and (public.audit_area(a.entity) is null or public.audit_row_ok(a.company_id, a.entity, a.entity_id, a.data)) and a.action in (''insert'',''delete'')']);
-- «سجل التغييرات» inside governance and legal affairs, for the people of that area (the general log stays with the owner and admin)
create or replace function public.area_changes(p_company uuid, p_area text, p_from date, p_to date, p_ref text default null)
returns table(id bigint, at timestamptz, actor text, action text, entity text, entity_id text, label text, field text, old_value text, new_value text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (case p_area when 'gov' then p_company in (select public.gov_read_cos()) when 'legal' then p_company in (select public.legal_dept_read_cos()) when 'grc' then p_company in (select public.grc_cos('read')) else false end) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 400 then raise exception 'الفترة سنة واحدة على الأكثر في كل مرة'; end if;
  return query
  with a as (select l.* from public.audit_log l where l.company_id = p_company and l.at >= p_from and l.at < p_to + 1
       and case p_area when 'grc' then l.entity in ('risks','risk_actions','risk_appetite') or l.entity like 'grc\_%' or l.entity like 'audit\_%' or l.entity like 'bcm\_%' or l.entity like 'pdpl\_%' or l.entity like 'vendor\_%' or l.entity like 'capa%' or l.entity like 'calib%'
                       else public.audit_area(l.entity) = p_area and public.audit_row_ok(l.company_id, l.entity, l.entity_id, l.data) end
       and (p_ref is null or l.entity_id = p_ref or public.audit_ref(l.entity, l.entity_id, l.data) = p_ref or coalesce(l.data->'new'->>'meeting_id', l.data->>'meeting_id') = p_ref)
     order by l.at desc, l.id desc limit 1500)
  select a.id, a.at, coalesce((select coalesce(e.full_name, u.email) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company left join public.employees e on e.id = m.employee_id where u.id = a.actor limit 1),
           case when a.via = 'server' then 'خادم وعد / قاعدة البيانات' else '—' end), a.action, a.entity, a.entity_id,
         case when a.action = 'update' then coalesce(a.data->'new'->>'no', a.data->'new'->>'title', a.data->'new'->>'name') else coalesce(a.data->>'no', a.data->>'title', a.data->>'name') end, k.key, left(k.ov, 300), left(k.nv, 300)
    from a left join lateral (select n.key, o.value #>> '{}' ov, n.value #>> '{}' nv from jsonb_each(coalesce(a.data->'new', '{}'::jsonb)) n left join jsonb_each(coalesce(a.data->'old', '{}'::jsonb)) o on o.key = n.key
       where a.action = 'update' and o.value is distinct from n.value and n.key not in ('updated_at','created_at') and n.key !~ '(token|hash|secret|password|^data$|signature)') k on true
   where a.action <> 'update' or k.key is not null order by a.at desc, a.id desc;
end $$;
revoke all on function public.area_changes(uuid, text, date, date, text) from public, anon;
grant execute on function public.area_changes(uuid, text, date, date, text) to authenticated;

-- the company's copy of its data: reports the caller may not see (whistleblowing, confidential legal files), individual evaluation answers
-- and private links stay out; the file says how many records were held back, per table
create or replace function public.export_wall(p_table text, p_company uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare hid text := '(select public.legal_hidden_ids())';
begin
  if p_table = 'wb_cases' then return 'public.wb_sees(id)'; elsif p_table like 'wb\_%' then return 'public.wb_sees(case_id)'; end if;
  if p_table in ('gov_eval_answers','gov_member_links') then return 'false'; end if;
  if p_table = 'audit_log' then return '(public.audit_area(entity) is null or public.audit_row_ok(company_id, entity, entity_id, data))'; end if;
  if p_table in ('legal_cases','legal_matters','legal_executions','legal_notices','legal_holds','law_firm_requests') then return 'id not in ' || hid; end if;
  if p_table = 'legal_access' then return 'ref_id not in ' || hid; end if;
  return (select string_agg(format('(%I is null or %I not in %s)', a.attname, a.attname, hid), ' and ') from pg_attribute a
           where a.attrelid = ('public.' || quote_ident(p_table))::regclass and not a.attisdropped and a.attnum > 0
             and ((p_table like 'legal\_%' and a.attname in ('case_id','matter_id','execution_id','hold_id','parent_id')) or (p_table like 'law\_firm\_%' and a.attname = 'request_id')));
end $$;
-- may I handle this report? (the export and the inbox ask the same question; section 9 completes it with the direct route)
create or replace function public.wb_sees(p_case uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.wb_cases c where c.id = p_case and c.company_id in (select public.grc_cos('cases')) and not ((select auth.uid()) = any(c.excluded)))
$$;
revoke all on function public.export_wall(text, uuid), public.wb_sees(uuid) from public, anon, authenticated;
select public.b7_patch('public.company_export_data(uuid, boolean)', array[
  'for t in select key tbl, value #>> ''{}'' cond from jsonb_each(f) order by key loop', 'for t in select key tbl, value #>> ''{}'' cond from jsonb_each(f) order by key loop
    wall := public.export_wall(t.tbl, p_company);
    if wall is not null then
      execute format(''select count(*) from public.%I x where %s and not coalesce((%s), false)'', t.tbl, t.cond, wall) into k7;
      if k7 > 0 then held := held || jsonb_build_object(t.tbl, k7); end if;
      t.cond := t.cond || '' and ('' || wall || '')'';
    end if;',
  'rows jsonb; strip text[];', 'rows jsonb; wall text; k7 int; held jsonb := ''{}''; strip text[];',
  '''tables'', res,', '''tables'', res, ''withheld'', held,']);

-- the legal registers join the change log (never recorded before)
do $$
declare t text;
begin
  foreach t in array array['legal_cases','legal_hearings','legal_matters','legal_matter_tasks','legal_notices','legal_executions','legal_collections','legal_case_fees','legal_poas','legal_poa_uses','legal_entities','legal_entity_people','legal_entity_events',
                           'legal_ip','legal_obligations','legal_holds','legal_files','legal_time','legal_templates','legal_requests','legal_team','legal_access','contract_clauses','agreement_signatures'] loop
    if not exists(select 1 from pg_trigger g join pg_proc p on p.oid = g.tgfoid where g.tgrelid = ('public.' || t)::regclass and p.proname = 'audit_trigger') then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
-- cases and matters are closed, not deleted (their hearings, fees and collections went with them)
create or replace function public.legal_no_delete() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
  raise exception 'لا تُحذف القضايا والمسائل: أغلقها فتبقى في الأرشيف' using errcode = '42501';
end $$;
create trigger ab_legal_no_delete before delete on public.legal_cases for each row execute function public.legal_no_delete();
create trigger ab_legal_no_delete before delete on public.legal_matters for each row execute function public.legal_no_delete();

-- ================= 4. the board: attendance, agenda items, results, minutes that lock =================
alter table public.gov_meetings add column if not exists ended_at timestamptz;
alter table public.gov_meetings add column if not exists minutes_version int not null default 1;
alter table public.gov_meetings add column if not exists minutes_hash text;
alter table public.gov_meetings add column if not exists minutes_by_name text;
alter table public.gov_meetings add column if not exists correction_reason text check (length(correction_reason) <= 1000);
alter table public.gov_minute_acts add column if not exists text_hash text;
alter table public.gov_minute_acts add column if not exists signer_name text;
alter table public.gov_minute_acts add column if not exists signer_role text;
alter table public.gov_minute_acts add column if not exists via text check (via in ('account','link'));
alter table public.gov_minute_acts add column if not exists user_id uuid;
alter table public.gov_minute_acts add column if not exists ip text;
alter table public.gov_minute_acts add column if not exists signature text check (signature is null or length(signature) <= 300000);
alter table public.gov_bodies add column if not exists maj_base text not null default 'cast' check (maj_base in ('cast','present','members'));
alter table public.gov_bodies add column if not exists maj_pct numeric(5,2) not null default 50 check (maj_pct >= 0 and maj_pct < 100);
alter table public.gov_bodies add column if not exists chair_casting boolean not null default false;
alter table public.gov_bodies add column if not exists quorum_pct numeric(5,2) check (quorum_pct > 0 and quorum_pct <= 100);
alter table public.gov_bodies add column if not exists notice_days int check (notice_days between 0 and 90);
create table public.gov_agenda_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  meeting_id uuid not null references public.gov_meetings(id) on delete cascade,
  seq int not null default 1 check (seq between 1 and 200),
  title text not null check (length(btrim(title)) between 2 and 300),
  kind text not null default 'decision' check (kind in ('decision','discussion','info')),
  presenter text check (length(presenter) <= 150),
  minutes_planned int check (minutes_planned between 1 and 600),
  discussion text check (length(discussion) <= 8000),
  created_at timestamptz not null default now()
);
create table public.gov_attendance (
  company_id uuid not null references public.companies(id) on delete cascade,
  meeting_id uuid not null references public.gov_meetings(id) on delete cascade,
  member_id uuid not null references public.gov_members(id) on delete cascade,
  status text not null check (status in ('present','remote','proxy','excused','absent')),
  proxy_for text check (length(proxy_for) <= 150),
  primary key (meeting_id, member_id)
);
create table public.gov_minutes_versions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  meeting_id uuid not null references public.gov_meetings(id) on delete cascade,
  version int not null,
  prev_id uuid references public.gov_minutes_versions(id),
  content jsonb not null,
  text_hash text not null,
  signatures jsonb not null default '[]',
  missing jsonb not null default '[]',
  reason text,
  approved_at timestamptz not null, approved_by uuid, approved_by_name text,
  superseded_at timestamptz,
  unique (meeting_id, version)
);
alter table public.gov_docs add column if not exists agenda_id uuid references public.gov_agenda_items(id) on delete set null;
alter table public.gov_docs add column if not exists seq int not null default 100;
alter table public.gov_resolutions add column if not exists agenda_id uuid references public.gov_agenda_items(id) on delete set null;
alter table public.gov_resolutions add column if not exists outcome text check (outcome in ('approved','rejected','postponed'));
alter table public.gov_resolutions add column if not exists outcome_on date;
alter table public.gov_resolutions add column if not exists outcome_note text check (length(outcome_note) <= 2000);
alter table public.gov_resolutions add column if not exists vote_result jsonb;
alter table public.gov_resolutions alter column votes_for type bigint, alter column votes_against type bigint, alter column votes_abstain type bigint;   -- votes by shares
alter table public.gov_votes drop constraint if exists gov_votes_note_check;
alter table public.gov_votes add constraint gov_votes_note_check check (length(note) <= 4000);
create index gov_agenda_items_meet on public.gov_agenda_items(meeting_id, seq);
create index gov_agenda_items_co on public.gov_agenda_items(company_id);
create index gov_attendance_co on public.gov_attendance(company_id);
create index gov_attendance_mem on public.gov_attendance(member_id);
create index gov_minutes_versions_co on public.gov_minutes_versions(company_id);
create index gov_minutes_versions_prev on public.gov_minutes_versions(prev_id);
create index gov_docs_agenda on public.gov_docs(agenda_id);
create index gov_resolutions_agenda on public.gov_resolutions(agenda_id);

-- is a vote carried? Counted on the votes cast, those present or all voting members; a tie goes with the chair only where the company's own
-- articles say so. The company sets the rule («للتحقق»); pure.
create or replace function public.gov_vote_result(p_for numeric, p_against numeric, p_abstain numeric, p_present numeric, p_members numeric, p_base text, p_pct numeric, p_chair text, p_casting boolean) returns jsonb
language sql immutable set search_path = public as $$
  select jsonb_build_object('base', b, 'needed_pct', p_pct, 'pct', case when b > 0 then round(100 * p_for / b, 2) else 0 end, 'tie', p_for = p_against and p_for > 0,
    'casting', p_casting and p_for = p_against and p_for > 0 and p_chair in ('for','against'),
    'passed', case when p_casting and p_for = p_against and p_for > 0 and p_chair in ('for','against') then p_chair = 'for' else b > 0 and p_for > 0 and p_for * 100 > b * p_pct end)
  from (select case p_base when 'members' then p_members when 'present' then greatest(p_present, p_for + p_against + p_abstain) else p_for + p_against end b) x
$$;

-- ================= 3b. shareholders: the register, its moves, assemblies and voting by shares =================
create or replace function public.share_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.legal_dept_cos() union select c from public.gov_cos() c where public.tier_ok(c, 'enterprise')
$$;
create or replace function public.share_read_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.legal_dept_read_cos() union select c from public.gov_read_cos() c where public.tier_ok(c, 'enterprise')
$$;
revoke all on function public.share_cos(), public.share_read_cos() from public, anon;
grant execute on function public.share_cos(), public.share_read_cos() to authenticated;
create table public.share_holders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, name text not null check (length(btrim(name)) between 2 and 200),
  kind text not null default 'person' check (kind in ('person','company','fund','government')),
  id_no text check (length(id_no) <= 40), nationality text check (length(nationality) <= 80), phone text check (length(phone) <= 40), email text check (length(email) <= 200), address text check (length(address) <= 300),
  notes text check (length(notes) <= 1000),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
-- the balance of a shareholder is the sum of the moves: a move is never changed, a wrong one is reversed by another
create table public.share_moves (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, kind text not null check (kind in ('issue','transfer','cancel')),
  from_holder uuid references public.share_holders(id), to_holder uuid references public.share_holders(id),
  shares bigint not null check (shares > 0), moved_on date not null, price numeric(16,2) check (price >= 0),
  doc_ref text check (length(doc_ref) <= 200), note text check (length(note) <= 1000),
  by_name text, created_at timestamptz not null default now(),
  check ((kind = 'issue' and from_holder is null and to_holder is not null) or (kind = 'cancel' and from_holder is not null and to_holder is null) or (kind = 'transfer' and from_holder is not null and to_holder is not null and from_holder <> to_holder)),
  unique (company_id, no)
);
create table public.gov_share_att (
  company_id uuid not null references public.companies(id) on delete cascade,
  meeting_id uuid not null references public.gov_meetings(id) on delete cascade,
  holder_id uuid not null references public.share_holders(id),
  shares bigint not null default 0, mode text not null default 'present' check (mode in ('present','remote','proxy')), proxy_name text check (length(proxy_name) <= 150),
  primary key (meeting_id, holder_id)
);
create table public.gov_share_votes (
  company_id uuid not null references public.companies(id) on delete cascade,
  resolution_id uuid not null references public.gov_resolutions(id) on delete cascade,
  holder_id uuid not null references public.share_holders(id),
  shares bigint not null, vote text not null check (vote in ('for','against','abstain')),
  primary key (resolution_id, holder_id)
);
create index share_moves_co on public.share_moves(company_id, moved_on);
create index share_moves_from on public.share_moves(from_holder);
create index share_moves_to on public.share_moves(to_holder);
create index gov_share_att_co on public.gov_share_att(company_id);
create index gov_share_att_h on public.gov_share_att(holder_id);
create index gov_share_votes_co on public.gov_share_votes(company_id);
create index gov_share_votes_h on public.gov_share_votes(holder_id);
create or replace function public.share_balance(p_holder uuid, p_at date) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when to_holder = p_holder then shares else -shares end), 0)::bigint from public.share_moves where p_holder in (from_holder, to_holder) and moved_on <= p_at
$$;
create or replace function public.share_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op <> 'INSERT' then
    if tg_op = 'DELETE' and (public.purging() or not exists(select 1 from public.companies where id = old.company_id)) then return old; end if;
    raise exception 'حركات الأسهم لا تُعدّل ولا تُحذف: سجّل حركة عكسية' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtext('shares:' || new.company_id::text));
  if exists(select 1 from unnest(array[new.from_holder, new.to_holder]) h where h is not null and not exists(select 1 from public.share_holders s where s.id = h and s.company_id = new.company_id)) then raise exception 'المساهم ليس في منشأتك'; end if;
  if new.moved_on > public.riyadh_today() then raise exception 'تاريخ الحركة لا يكون قادما'; end if;
  if new.from_holder is not null and least(public.share_balance(new.from_holder, new.moved_on), public.share_balance(new.from_holder, 'infinity')) < new.shares then raise exception 'رصيد المساهم أقل من عدد الأسهم'; end if;
  new.no := public.next_doc_no(new.company_id, 'SH'); new.by_name := public.signer_name(new.company_id); new.created_at := now();
  return new;
end $$;
create trigger share_guard before insert or update or delete on public.share_moves for each row execute function public.share_guard();
create or replace function public.share_holder_no() returns trigger language plpgsql security definer set search_path = public as $$
begin if new.no is null or btrim(new.no) = '' then new.no := public.next_doc_no(new.company_id, 'SHR'); end if; return new; end $$;
create trigger share_holder_no before insert on public.share_holders for each row execute function public.share_holder_no();
create or replace function public.share_register(p_company uuid, p_at date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_at, public.riyadh_today()); tot numeric;
begin
  if p_company not in (select public.share_read_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(sum(public.share_balance(id, d)), 0) into tot from public.share_holders where company_id = p_company;
  return jsonb_build_object('at', d, 'capital_shares', tot, 'rows', coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'no', h.no, 'name', h.name, 'kind', h.kind, 'id_no', h.id_no, 'shares', b, 'pct', case when tot > 0 then round(100 * b / tot, 4) else 0 end) order by b desc, h.name)
     from (select h.*, public.share_balance(h.id, d) b from public.share_holders h where h.company_id = p_company) h), '[]'));
end $$;
-- a first register from the partners already recorded on the company's own entity (their number of shares)
create or replace function public.share_seed(p_entity uuid, p_on date) returns int
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; p record; h uuid; n int := 0;
begin
  select * into e from public.legal_entities where id = p_entity;
  if not found or e.company_id not in (select public.share_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from public.share_moves where company_id = e.company_id) then raise exception 'سجل المساهمين بدأ من قبل'; end if;
  for p in select * from public.legal_entity_people where entity_id = p_entity and role in ('shareholder','partner') and coalesce(shares, 0) > 0 and (to_on is null or to_on >= p_on) loop
    insert into public.share_holders(company_id, name, id_no, nationality) values (e.company_id, p.name, p.id_no, p.nationality) returning id into h;
    insert into public.share_moves(company_id, kind, to_holder, shares, moved_on, note) values (e.company_id, 'issue', h, p.shares, p_on, 'رصيد أول من سجل الشركاء'); n := n + 1;
  end loop;
  if n = 0 then raise exception 'لا يوجد شركاء بعدد أسهم في الكيان'; end if;
  return n;
end $$;
create or replace function public.gov_share_att_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare d date;
begin
  select (m.at at time zone 'Asia/Riyadh')::date into d from public.gov_meetings m join public.gov_bodies b on b.id = m.body_id where m.id = new.meeting_id and m.company_id = new.company_id and b.kind = 'assembly';
  if d is null then raise exception 'تسجيل الأسهم للجمعية العامة فقط'; end if;
  if not exists(select 1 from public.share_holders where id = new.holder_id and company_id = new.company_id) then raise exception 'المساهم ليس في منشأتك'; end if;
  new.shares := public.share_balance(new.holder_id, d);
  if new.shares <= 0 then raise exception 'لا يملك هذا المساهم أسهما بتاريخ الجمعية'; end if;
  if new.mode = 'proxy' and length(btrim(coalesce(new.proxy_name, ''))) < 2 then raise exception 'اكتب اسم الوكيل'; end if;
  return new;
end $$;
create trigger gov_share_att_guard before insert or update on public.gov_share_att for each row execute function public.gov_share_att_guard();
create or replace function public.gov_share_quorum(p_meeting uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_meetings; rep numeric; cap numeric; q numeric;
begin
  select * into m from public.gov_meetings where id = p_meeting;
  if not found or not (m.company_id in (select public.gov_read_cos()) or m.company_id in (select public.share_read_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(sum(shares), 0) into rep from public.gov_share_att where meeting_id = p_meeting;
  select coalesce(sum(public.share_balance(id, (m.at at time zone 'Asia/Riyadh')::date)), 0) into cap from public.share_holders where company_id = m.company_id;
  select quorum_pct into q from public.gov_bodies where id = m.body_id;
  return jsonb_build_object('represented', rep, 'capital', cap, 'pct', case when cap > 0 then round(100 * rep / cap, 2) else 0 end, 'required', q, 'met', case when q is null or cap = 0 then null else 100 * rep >= q * cap end);
end $$;
-- the votes of an assembly: one choice per attending shareholder, counted by his shares; recorded once and closed
create or replace function public.gov_share_vote(p_res uuid, p_votes jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.gov_resolutions; b public.gov_bodies; f numeric; a numeric; n numeric; rep numeric; cap numeric; q jsonb;
begin
  select * into r from public.gov_resolutions where id = p_res for update;
  if not found or r.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into b from public.gov_bodies where id = r.body_id;
  if b.kind <> 'assembly' or r.meeting_id is null then raise exception 'التصويت بالأسهم لقرارات الجمعية العامة'; end if;
  if r.vote_status = 'closed' then raise exception 'أُغلق التصويت على هذا القرار'; end if;
  if exists(select 1 from jsonb_each_text(coalesce(p_votes, '{}')) v where v.value not in ('for','against','abstain') or not exists(select 1 from public.gov_share_att x where x.meeting_id = r.meeting_id and x.holder_id::text = v.key)) then raise exception 'صوت لمساهم لم يُسجل حضوره'; end if;
  insert into public.gov_share_votes(company_id, resolution_id, holder_id, shares, vote) select r.company_id, p_res, x.holder_id, x.shares, coalesce(p_votes->>(x.holder_id::text), 'abstain') from public.gov_share_att x where x.meeting_id = r.meeting_id;
  select coalesce(sum(shares) filter (where vote = 'for'), 0), coalesce(sum(shares) filter (where vote = 'against'), 0), coalesce(sum(shares) filter (where vote = 'abstain'), 0), coalesce(sum(shares), 0) into f, a, n, rep from public.gov_share_votes where resolution_id = p_res;
  if rep = 0 then raise exception 'سجّل المساهمين الحاضرين أولا'; end if;
  cap := (public.gov_share_quorum(r.meeting_id)->>'capital')::numeric;
  q := public.gov_vote_result(f, a, n, rep, cap, b.maj_base, b.maj_pct, null, false) || jsonb_build_object('rule', b.maj_base, 'by_shares', true);
  update public.gov_resolutions set vote_status = 'closed', votes_for = f, votes_against = a, votes_abstain = n, vote_result = q, outcome = case when (q->>'passed')::boolean then 'approved' else 'rejected' end where id = p_res;
  return q;
end $$;
-- the exact content of the minutes: what is hashed, signed, printed and kept
create or replace function public.gov_minutes_content(p_meeting uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('no', m.no, 'version', m.minutes_version, 'body', b.name, 'kind', b.kind,
    'at', to_char(m.at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ended_at', to_char(m.ended_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'place', m.place, 'agenda', m.agenda, 'attendees', m.attendees, 'quorum', m.quorum_met,
    'minutes', m.minutes, 'reason', m.correction_reason,
    'items', coalesce((select jsonb_agg(jsonb_build_object('seq', i.seq, 'title', i.title, 'kind', i.kind, 'presenter', i.presenter, 'discussion', i.discussion) order by i.seq, i.id) from public.gov_agenda_items i where i.meeting_id = m.id), '[]'),
    'attendance', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'role', g.role, 'status', a.status, 'proxy_for', a.proxy_for) order by g.name, g.id) from public.gov_attendance a join public.gov_members g on g.id = a.member_id where a.meeting_id = m.id), '[]'),
    'resolutions', coalesce((select jsonb_agg(jsonb_build_object('no', r.no, 'text', r.text, 'item', (select i.seq from public.gov_agenda_items i where i.id = r.agenda_id), 'outcome', r.outcome, 'note', r.outcome_note,
        'for', r.votes_for, 'against', r.votes_against, 'abstain', r.votes_abstain,
        'views', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'vote', v.vote, 'note', v.note) order by g.name, g.id) from public.gov_votes v join public.gov_members g on g.id = v.member_id
                            where v.resolution_id = r.id and v.vote <> 'for'), '[]')) order by r.no) from public.gov_resolutions r where r.meeting_id = m.id), '[]'),
    'shares', coalesce((select jsonb_agg(jsonb_build_object('name', h.name, 'shares', x.shares, 'mode', x.mode, 'proxy', x.proxy_name) order by h.name, h.id) from public.gov_share_att x join public.share_holders h on h.id = x.holder_id where x.meeting_id = m.id), '[]'))
  from public.gov_meetings m join public.gov_bodies b on b.id = m.body_id where m.id = p_meeting
$$;
create or replace function public.gov_minutes_sha(p_content jsonb) returns text language sql immutable set search_path = public as $$
  select encode(sha256(convert_to(p_content::text, 'UTF8')), 'hex')
$$;

-- locking. A meeting whose minutes are approved cannot change or be deleted by anyone, whatever the route; only a correction (which opens a
-- new version and leaves the approved one as it was) unlocks the working copy, inside its own function.
create or replace function public.gov_unlocked() returns boolean language sql stable set search_path = public as $$
  select coalesce(current_setting('waad.gov_correct', true), '') = 'on'
$$;
create or replace function public.gov_minutes_guard() returns trigger language plpgsql set search_path = public as $$
declare direct boolean := current_user in ('authenticated','anon');
begin
  if tg_op = 'DELETE' then
    if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    if old.minutes_status = 'approved' or old.minutes_version > 1 or public.gov_meeting_kept(old.id) then raise exception 'الاجتماع له محضر معتمد أو تواقيع أو أصوات: لا يُحذف'; end if;
    return old;
  end if;
  if tg_op = 'INSERT' then
    new.minutes_status := 'draft'; new.minutes_round := 0; new.minutes_approved_at := null; new.minutes_version := 1; new.minutes_hash := null; new.minutes_by_name := null; new.correction_reason := null;
    return new;
  end if;
  if direct and (new.minutes_status, new.minutes_round, new.minutes_approved_at, new.minutes_version, new.minutes_hash, new.minutes_by_name, new.correction_reason)
     is distinct from (old.minutes_status, old.minutes_round, old.minutes_approved_at, old.minutes_version, old.minutes_hash, old.minutes_by_name, old.correction_reason) then
    raise exception 'حالة المحضر تتغير من خطوات اعتماده فقط' using errcode = '42501'; end if;
  if old.minutes_status = 'approved' and not public.gov_unlocked() and to_jsonb(new) is distinct from to_jsonb(old) then
    raise exception 'اعتُمد المحضر وقُفل: التصحيح يكون بإصدار جديد مرتبط به' using errcode = '42501'; end if;
  if old.minutes_status = 'circulated' and new.minutes_status = 'circulated'
     and (new.minutes, new.at, new.ended_at, new.place, new.agenda, new.attendees, new.quorum_met, new.body_id) is distinct from (old.minutes, old.at, old.ended_at, old.place, old.agenda, old.attendees, old.quorum_met, old.body_id) then
    new.minutes_status := 'draft'; end if;
  return new;
end $$;
create or replace function public.gov_meeting_kept(p_meeting uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.gov_minutes_versions where meeting_id = p_meeting) or exists(select 1 from public.gov_minute_acts where meeting_id = p_meeting and action = 'sign')
      or exists(select 1 from public.gov_resolutions where meeting_id = p_meeting and vote_status is not null)
$$;
drop trigger gov_minutes_guard on public.gov_meetings;
create trigger gov_minutes_guard before insert or update or delete on public.gov_meetings for each row execute function public.gov_minutes_guard();

-- everything the minutes are made of follows the same lock; a change while they are shown to members sends them back to draft
create or replace function public.gov_part_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end; n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end; mid uuid; st text; same boolean := false; co uuid := coalesce((n->>'company_id')::uuid, (o->>'company_id')::uuid);
begin
  if tg_op = 'DELETE' and (public.purging() or not exists(select 1 from public.companies where id = co)) then return old; end if;
  if tg_table_name = 'gov_resolutions' and tg_op = 'UPDATE' then   -- following up a decision goes on after the minutes are approved
    same := (n - array['status','followup','done_on','due','owner_name','owner_emp']) = (o - array['status','followup','done_on','due','owner_name','owner_emp']);
  elsif tg_table_name = 'gov_docs' and tg_op = 'UPDATE' then same := (n - array['data','path','size']) = (o - array['data','path','size']);   -- the file moves to storage
  end if;
  if same then return new; end if;
  for mid in select distinct x::uuid from unnest(array[o->>'meeting_id', n->>'meeting_id']) x where x is not null loop
    select minutes_status into st from public.gov_meetings where id = mid;
    if st = 'approved' and not public.gov_unlocked() then raise exception 'اعتُمد المحضر وقُفل: التصحيح يكون بإصدار جديد مرتبط به' using errcode = '42501'; end if;
    if st = 'circulated' and tg_table_name <> 'gov_docs' then update public.gov_meetings set minutes_status = 'draft' where id = mid; end if;
  end loop;
  if tg_op = 'DELETE' then return old; end if;
  if n->>'meeting_id' is not null and not exists(select 1 from public.gov_meetings where id = (n->>'meeting_id')::uuid and company_id = co) then raise exception 'الاجتماع ليس في منشأتك'; end if;
  if n->>'agenda_id' is not null and not exists(select 1 from public.gov_agenda_items i where i.id = (n->>'agenda_id')::uuid and i.meeting_id = (n->>'meeting_id')::uuid) then raise exception 'البند ليس في جدول أعمال هذا الاجتماع'; end if;
  if tg_table_name = 'gov_attendance' and not exists(select 1 from public.gov_members g join public.gov_meetings m on m.body_id = g.body_id where g.id = (n->>'member_id')::uuid and m.id = (n->>'meeting_id')::uuid) then raise exception 'العضو ليس في هذا المجلس أو اللجنة'; end if;
  return new;
end $$;
create trigger zy_gov_part before insert or update or delete on public.gov_agenda_items for each row execute function public.gov_part_guard();
create trigger zy_gov_part before insert or update or delete on public.gov_attendance for each row execute function public.gov_part_guard();
create trigger zy_gov_part before insert or update or delete on public.gov_docs for each row execute function public.gov_part_guard();
create trigger zy_gov_part before insert or update or delete on public.gov_resolutions for each row execute function public.gov_part_guard();
create trigger zy_gov_part before insert or update or delete on public.gov_share_att for each row execute function public.gov_part_guard();
create or replace function public.gov_frozen() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' and (public.purging() or not exists(select 1 from public.companies where id = old.company_id)) then return old; end if;
  if tg_op = 'UPDATE' and tg_table_name = 'gov_minutes_versions' and old.superseded_at is null and (to_jsonb(new) - 'superseded_at') = (to_jsonb(old) - 'superseded_at') then return new; end if;
  raise exception 'إصدار المحضر المعتمد لا يُعدّل ولا يُحذف' using errcode = '42501';
end $$;
create trigger gov_frozen before update or delete on public.gov_minutes_versions for each row execute function public.gov_frozen();

-- votes: the counts, the state and the text of a decision put to the vote move only through the voting functions; what was voted on stays
create or replace function public.gov_res_lock() returns trigger language plpgsql set search_path = public as $$
declare direct boolean := current_user in ('authenticated','anon');
begin
  if tg_op = 'DELETE' then
    if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    if old.vote_status is not null then raise exception 'جرى على القرار تصويت: لا يُحذف'; end if;
    return old;
  end if;
  if tg_op = 'INSERT' then
    if direct then new.vote_status := null; new.vote_ends := null; new.vote_result := null; end if;
    if new.outcome is not null then new.outcome_on := coalesce(new.outcome_on, public.riyadh_today()); if new.outcome = 'rejected' then new.status := 'cancelled'; end if; end if;
    return new;
  end if;
  if direct then
    if (new.vote_status, new.vote_ends, new.vote_result) is distinct from (old.vote_status, old.vote_ends, old.vote_result) then raise exception 'التصويت يُفتح ويُغلق من زره فقط' using errcode = '42501'; end if;
    if old.vote_status is not null and new.text is distinct from old.text then raise exception 'فُتح التصويت على هذا النص: لا يُعدّل' using errcode = '42501'; end if;
    if old.vote_status = 'closed' and (new.votes_for, new.votes_against, new.votes_abstain) is distinct from (old.votes_for, old.votes_against, old.votes_abstain) then raise exception 'أُغلق التصويت: لا تُعدّل أعداده' using errcode = '42501'; end if;
    if old.vote_status = 'closed' and new.outcome is distinct from old.outcome and new.outcome is distinct from 'postponed' then raise exception 'نتيجة القرار من التصويت' using errcode = '42501'; end if;
  end if;
  if new.outcome is distinct from old.outcome then
    new.outcome_on := case when new.outcome is null then null else public.riyadh_today() end;
    if new.outcome = 'rejected' then new.status := 'cancelled'; elsif old.outcome = 'rejected' and new.status = 'cancelled' then new.status := 'open'; end if;
  end if;
  return new;
end $$;
create trigger ab_gov_res_lock before insert or update or delete on public.gov_resolutions for each row execute function public.gov_res_lock();
-- a member who voted, signed or attended ends his membership by date; deleting him would delete his votes and signatures
create or replace function public.gov_member_keep() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
  if tg_table_name = 'gov_members' then
    if exists(select 1 from public.gov_votes where member_id = old.id) or exists(select 1 from public.gov_minute_acts where member_id = old.id) or exists(select 1 from public.gov_attendance where member_id = old.id) or exists(select 1 from public.gov_disclosures where member_id = old.id) then
      raise exception 'للعضو أصوات أو تواقيع أو إفصاح: أنهِ عضويته بتاريخ بدل حذفه'; end if;
  elsif exists(select 1 from public.gov_meetings m where m.body_id = old.id) or exists(select 1 from public.gov_resolutions r where r.body_id = old.id) then
    raise exception 'للمجلس أو اللجنة اجتماعات أو قرارات: اجعله منتهيا بدل حذفه'; end if;
  return old;
end $$;
create trigger ab_gov_keep before delete on public.gov_members for each row execute function public.gov_member_keep();
create trigger ab_gov_keep before delete on public.gov_bodies for each row execute function public.gov_member_keep();

-- who must sign: everyone recorded as present (in person, remotely or by proxy) and the secretary; without an attendance record, every current member
create or replace function public.gov_minutes_signers(p_meeting uuid) returns table(member_id uuid, name text, role text)
language sql stable security definer set search_path = public as $$
  select g.id, g.name, g.role from public.gov_meetings m join public.gov_members g on g.body_id = m.body_id
   where m.id = p_meeting and (g.since is null or g.since <= (m.at at time zone 'Asia/Riyadh')::date) and (g.until is null or g.until >= (m.at at time zone 'Asia/Riyadh')::date)
     and case when exists(select 1 from public.gov_attendance a where a.meeting_id = m.id)
              then g.role = 'secretary' or exists(select 1 from public.gov_attendance a where a.meeting_id = m.id and a.member_id = g.id and a.status in ('present','remote','proxy'))
              else g.role <> 'observer' end
$$;
create or replace function public.gov_minutes_circulate(p_meeting uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.gov_meetings;
begin
  select * into m from public.gov_meetings where id = p_meeting for update;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.minutes_status = 'approved' then raise exception 'اعتُمد المحضر'; end if;
  if length(btrim(coalesce(m.minutes, ''))) < 10 and not exists(select 1 from public.gov_agenda_items where meeting_id = p_meeting and length(btrim(coalesce(discussion, ''))) >= 10) then raise exception 'اكتب المحضر أولا'; end if;
  update public.gov_meetings set minutes_status = 'circulated', minutes_round = minutes_round + 1, minutes_hash = public.gov_minutes_sha(public.gov_minutes_content(p_meeting)) where id = p_meeting;
end $$;
drop function public.gov_minutes_do(uuid, uuid, text, text);
create or replace function public.gov_minutes_do(p_member uuid, p_meeting uuid, p_action text, p_note text, p_name text, p_sign text, p_via text) returns void
language plpgsql security definer set search_path = public as $$
declare m public.gov_meetings; g public.gov_members; h text; hd json; v_ip text;
begin
  select * into g from public.gov_members where id = p_member;
  select * into m from public.gov_meetings where id = p_meeting for update;
  if g.id is null or m.id is null or m.body_id <> g.body_id then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  if g.until is not null and g.until < public.riyadh_today() then raise exception 'انتهت عضويتك' using errcode = '42501'; end if;
  if m.minutes_status <> 'circulated' then raise exception 'المحضر ليس معروضا للاعتماد'; end if;
  if p_action not in ('comment','approve','sign') then raise exception 'إجراء غير صحيح'; end if;
  if p_action = 'comment' and length(btrim(coalesce(p_note, ''))) < 2 then raise exception 'اكتب ملاحظتك'; end if;
  h := public.gov_minutes_sha(public.gov_minutes_content(p_meeting));
  if p_action <> 'comment' and h is distinct from m.minutes_hash then raise exception 'تغيّر المحضر بعد عرضه: اطلب عرضه من جديد'; end if;
  if p_action = 'sign' then
    if length(btrim(coalesce(p_name, ''))) < 3 then raise exception 'اكتب اسمك الكامل للتوقيع'; end if;
    if p_sign is not null and (length(p_sign) > 300000 or p_sign !~ '^data:image/png;base64,[A-Za-z0-9+/=]+$') then raise exception 'صورة التوقيع غير صحيحة'; end if;
  end if;
  begin hd := nullif(current_setting('request.headers', true), '')::json; exception when others then hd := null; end;
  v_ip := left(nullif(btrim(coalesce(hd->>'cf-connecting-ip', split_part(coalesce(hd->>'x-forwarded-for', ''), ',', 1), '')), ''), 64);
  if p_action = 'sign' then
    insert into public.gov_minute_acts(company_id, meeting_id, member_id, round, action, text_hash, signer_name, signer_role, via, user_id, ip) values (m.company_id, p_meeting, p_member, m.minutes_round, 'approve', h, g.name, g.role, p_via, (select auth.uid()), v_ip) on conflict do nothing;
  end if;
  insert into public.gov_minute_acts(company_id, meeting_id, member_id, round, action, note, text_hash, signer_name, signer_role, via, user_id, ip, signature)
  values (m.company_id, p_meeting, p_member, m.minutes_round, p_action, nullif(btrim(coalesce(p_note, '')), ''), h, coalesce(nullif(btrim(coalesce(p_name, '')), ''), g.name), g.role, p_via, (select auth.uid()), v_ip, case when p_action = 'sign' then p_sign end)
  on conflict (meeting_id, member_id, round, action) do update set note = case when excluded.action = 'comment' then left(gov_minute_acts.note || E'\n' || excluded.note, 4000) else gov_minute_acts.note end;   -- a signature is never rewritten
end $$;
drop function public.gov_minutes_act(uuid, text, text);
create or replace function public.gov_minutes_act(p_meeting uuid, p_action text, p_note text default null, p_name text default null, p_sign text default null) returns void
language plpgsql security definer set search_path = public as $$
declare mid uuid;
begin
  select g.id into mid from public.gov_members g join public.gov_meetings m on m.body_id = g.body_id
   where m.id = p_meeting and g.user_id = (select auth.uid()) and public.is_member(g.company_id) and public.aal_ok() and (g.until is null or g.until >= public.riyadh_today()) order by (g.role = 'chair') desc limit 1;
  if mid is null then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  perform public.gov_minutes_do(mid, p_meeting, p_action, p_note, p_name, p_sign, 'account');
end $$;
drop function public.gov_portal_minutes(text, uuid, text, text);
create or replace function public.gov_portal_minutes(p_token text, p_meeting uuid, p_action text, p_note text default null, p_name text default null, p_sign text default null) returns void
language plpgsql security definer set search_path = public as $$
begin perform public.gov_minutes_do((public.gov_member_by_token(p_token)).id, p_meeting, p_action, p_note, p_name, p_sign, 'link'); end $$;

create or replace function public.gov_minutes_missing(p_meeting uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('member_id', s.member_id, 'name', s.name, 'role', s.role) order by s.name), '[]') from public.gov_minutes_signers(p_meeting) s join public.gov_meetings m on m.id = p_meeting
   where not exists(select 1 from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = s.member_id and a.round = m.minutes_round and a.action = 'sign' and a.text_hash = m.minutes_hash)
$$;
drop function public.gov_minutes_finalize(uuid);
create or replace function public.gov_minutes_finalize(p_meeting uuid, p_missing jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = public as $$
declare m public.gov_meetings; ct jsonb; h text; ms jsonb; x jsonb; prev uuid; sg jsonb; v uuid; mr jsonb := '[]';
begin
  select * into m from public.gov_meetings where id = p_meeting for update;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.minutes_status <> 'circulated' then raise exception 'اعرض المحضر على الأعضاء أولا'; end if;
  ct := public.gov_minutes_content(p_meeting); h := public.gov_minutes_sha(ct);
  if h is distinct from m.minutes_hash then raise exception 'تغيّر المحضر بعد عرضه: أعد عرضه على الأعضاء'; end if;
  sg := coalesce((select jsonb_agg(jsonb_build_object('member_id', a.member_id, 'name', a.signer_name, 'role', a.signer_role, 'at', a.at, 'via', a.via, 'signature', a.signature) order by a.at) from public.gov_minute_acts a
     where a.meeting_id = m.id and a.round = m.minutes_round and a.action = 'sign' and a.text_hash = h), '[]');
  if jsonb_array_length(sg) = 0 then raise exception 'لا يُعتمد المحضر قبل أن يوقّعه عضو واحد على الأقل'; end if;
  ms := public.gov_minutes_missing(p_meeting);
  for x in select * from jsonb_array_elements(ms) loop
    if length(btrim(coalesce(p_missing->>(x->>'member_id'), ''))) < 5 then raise exception 'لم يوقّع %: اطلب توقيعه أو اكتب سبب غيابه', x->>'name'; end if;
    mr := mr || jsonb_build_array(x || jsonb_build_object('reason', left(btrim(p_missing->>(x->>'member_id')), 500)));
  end loop;
  select id into prev from public.gov_minutes_versions where meeting_id = m.id order by version desc limit 1;
  insert into public.gov_minutes_versions(company_id, meeting_id, version, prev_id, content, text_hash, signatures, missing, reason, approved_at, approved_by, approved_by_name)
  values (m.company_id, m.id, m.minutes_version, prev, ct, h, sg, mr, m.correction_reason, now(), (select auth.uid()), public.signer_name(m.company_id)) returning id into v;
  if prev is not null then update public.gov_minutes_versions set superseded_at = now() where id = prev; end if;
  update public.gov_meetings set minutes_status = 'approved', minutes_approved_at = now(), minutes_by_name = public.signer_name(m.company_id) where id = p_meeting;
  return jsonb_build_object('id', v, 'version', m.minutes_version, 'hash', h);
end $$;
-- a correction: the approved version stays, the working copy opens as the next version and goes through the whole cycle again
create or replace function public.gov_minutes_correct(p_meeting uuid, p_reason text) returns int
language plpgsql security definer set search_path = public as $$
declare m public.gov_meetings;
begin
  select * into m from public.gov_meetings where id = p_meeting for update;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.minutes_status <> 'approved' then raise exception 'التصحيح لمحضر معتمد'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب التصحيح'; end if;
  perform set_config('waad.gov_correct', 'on', true);
  update public.gov_meetings set minutes_status = 'draft', minutes_version = minutes_version + 1, minutes_hash = null, minutes_approved_at = null, minutes_by_name = null, correction_reason = btrim(p_reason) where id = p_meeting;
  perform set_config('waad.gov_correct', '', true);
  return m.minutes_version + 1;
end $$;
create or replace function public.gov_minutes_state(p_meeting uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_meetings;
begin
  select * into m from public.gov_meetings where id = p_meeting;
  if not found or m.company_id not in (select public.gov_read_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('status', m.minutes_status, 'round', m.minutes_round, 'version', m.minutes_version, 'approved_at', m.minutes_approved_at, 'hash', m.minutes_hash, 'reason', m.correction_reason,
    'missing', public.gov_minutes_missing(p_meeting), 'content', public.gov_minutes_content(p_meeting),
    'versions', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'version', v.version, 'at', v.approved_at, 'by', v.approved_by_name, 'hash', v.text_hash, 'reason', v.reason, 'superseded', v.superseded_at is not null, 'signed', jsonb_array_length(v.signatures)) order by v.version desc)
        from public.gov_minutes_versions v where v.meeting_id = m.id), '[]'),
    'members', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'role', g.role,
        'approved', exists(select 1 from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.round = m.minutes_round and a.action = 'approve'),
        'signed', (select a.at from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.round = m.minutes_round and a.action = 'sign'),
        'comments', coalesce((select jsonb_agg(jsonb_build_object('note', a.note, 'round', a.round, 'at', a.at) order by a.at) from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.action = 'comment'), '[]')) order by g.name)
      from public.gov_members g where g.body_id = m.body_id and (g.until is null or g.until >= public.riyadh_today())), '[]'));
end $$;
-- one approved version with its signatures (the secretariat, the owner, the body's members)
create or replace function public.gov_minutes_version(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v public.gov_minutes_versions;
begin
  select * into v from public.gov_minutes_versions where id = p_id;
  if not found or not (v.company_id in (select public.gov_read_cos()) or exists(select 1 from public.gov_meetings m where m.id = v.meeting_id and m.body_id in (select public.my_gov_bodies()))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return to_jsonb(v) - 'approved_by' || jsonb_build_object('latest', not exists(select 1 from public.gov_minutes_versions z where z.meeting_id = v.meeting_id and z.version > v.version), 'match', public.gov_minutes_sha(v.content) = v.text_hash);
end $$;
-- minutes approved before today: kept, readable and locked, as version 1 (their earlier signatures carried no name or hash)
insert into public.gov_minutes_versions(company_id, meeting_id, version, content, text_hash, signatures, approved_at, approved_by_name, reason)
select m.company_id, m.id, 1, x.c, public.gov_minutes_sha(x.c),
  coalesce((select jsonb_agg(jsonb_build_object('member_id', a.member_id, 'name', g.name, 'role', g.role, 'at', a.at, 'via', 'before') order by a.at) from public.gov_minute_acts a join public.gov_members g on g.id = a.member_id where a.meeting_id = m.id and a.round = m.minutes_round and a.action = 'sign'), '[]'),
  coalesce(m.minutes_approved_at, m.created_at), null, 'اعتُمد قبل حفظ الإصدارات'
  from public.gov_meetings m join public.gov_bodies b on b.id = m.body_id
  cross join lateral (select jsonb_build_object('no', m.no, 'version', 1, 'body', b.name, 'kind', b.kind, 'at', to_char(m.at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ended_at', null, 'place', m.place, 'agenda', m.agenda, 'attendees', m.attendees,
      'quorum', m.quorum_met, 'minutes', m.minutes, 'reason', null, 'items', '[]'::jsonb, 'attendance', '[]'::jsonb, 'shares', '[]'::jsonb,
      'resolutions', coalesce((select jsonb_agg(jsonb_build_object('no', r.no, 'text', r.text, 'for', r.votes_for, 'against', r.votes_against, 'abstain', r.votes_abstain, 'views', '[]'::jsonb) order by r.no) from public.gov_resolutions r where r.meeting_id = m.id), '[]')) c) x
 where m.minutes_status = 'approved';
-- minutes on show today have no hash yet: they are shown again (members' earlier approvals stay in the history)
select set_config('waad.gov_correct', 'on', false);
update public.gov_meetings m set minutes_hash = v.text_hash from public.gov_minutes_versions v where v.meeting_id = m.id and m.minutes_status = 'approved';
update public.gov_meetings set minutes_status = 'draft' where minutes_status = 'circulated';
select set_config('waad.gov_correct', '', false);

-- voting: a reason for «against» and «abstain» (kept in the minutes), and the result by the body's own rule
select public.b7_patch('public.gov_vote_member(uuid, uuid, text, text)', array[
  'raise exception ''اختر: موافق أو معارض أو ممتنع''; end if;', 'raise exception ''اختر: موافق أو معارض أو ممتنع''; end if;
  if p_vote <> ''for'' and length(btrim(coalesce(p_note, ''''))) < 3 then raise exception ''اكتب سبب المعارضة أو الامتناع: يُثبت في المحضر''; end if;']);
drop function public.gov_portal_vote(text, uuid, text);
create or replace function public.gov_portal_vote(p_token text, p_res uuid, p_vote text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
begin perform public.gov_vote_member((public.gov_member_by_token(p_token)).id, p_res, p_vote, p_note); end $$;
create or replace function public.gov_vote_close(p_res uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.gov_resolutions; b public.gov_bodies; f int; a int; n int; eligible int; pres int; ch text; q jsonb;
begin
  select * into r from public.gov_resolutions where id = p_res for update;
  if not found or r.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.vote_status is distinct from 'open' then raise exception 'التصويت غير مفتوح'; end if;
  select * into b from public.gov_bodies where id = r.body_id;
  select count(*) filter (where vote = 'for'), count(*) filter (where vote = 'against'), count(*) filter (where vote = 'abstain') into f, a, n from public.gov_votes where resolution_id = p_res;
  select count(*) into eligible from public.gov_members where body_id = r.body_id and role not in ('secretary','observer') and (until is null or until >= public.riyadh_today());
  select count(*) into pres from public.gov_attendance x join public.gov_members g on g.id = x.member_id where x.meeting_id = r.meeting_id and x.status in ('present','remote','proxy') and g.role not in ('secretary','observer');
  select v.vote into ch from public.gov_votes v join public.gov_members g on g.id = v.member_id where v.resolution_id = p_res and g.role = 'chair' limit 1;
  q := public.gov_vote_result(f, a, n, case when pres > 0 then pres else eligible end, eligible, b.maj_base, b.maj_pct, ch, b.chair_casting) || jsonb_build_object('rule', b.maj_base, 'eligible', eligible, 'not_voted', greatest(eligible - f - a - n, 0));
  update public.gov_resolutions set vote_status = 'closed', votes_for = f, votes_against = a, votes_abstain = n, vote_result = q, outcome = case when (q->>'passed')::boolean then 'approved' else 'rejected' end where id = p_res;
  return q || jsonb_build_object('for', f, 'against', a, 'abstain', n);
end $$;
-- a rejected or postponed decision is not «waiting to be carried out»
do $$
begin
  execute replace(replace(replace(pg_get_functiondef('public.gov_alerts(uuid)'::regprocedure), 'coalesce(btrim(minutes), '''') = '''')', 'coalesce(btrim(minutes), '''') = '''' and not exists(select 1 from public.gov_agenda_items i where i.meeting_id = gov_meetings.id and length(btrim(coalesce(i.discussion, ''''))) >= 10))'), 'status in (''open'',''in_progress'')', 'status in (''open'',''in_progress'') and coalesce(outcome, ''approved'') = ''approved'''), 'r.status in (''open'',''in_progress'') and coalesce(outcome', 'r.status in (''open'',''in_progress'') and coalesce(r.outcome');
end $$;

-- ================= 5. invitations, board pack, the member's file, disclosures =================
create table public.gov_invites (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('meeting','vote')),
  meeting_id uuid references public.gov_meetings(id) on delete cascade,
  resolution_id uuid references public.gov_resolutions(id) on delete cascade,
  member_id uuid not null references public.gov_members(id) on delete cascade,
  sent_at timestamptz not null default now(), sent_by_name text,
  seen_at timestamptz,
  rsvp text check (rsvp in ('yes','remote','no')), rsvp_note text check (length(rsvp_note) <= 500), rsvp_at timestamptz,
  check (num_nonnulls(meeting_id, resolution_id) = 1)
);
create unique index gov_invites_one on public.gov_invites(coalesce(meeting_id, resolution_id), member_id);
create index gov_invites_co on public.gov_invites(company_id);
create index gov_invites_mem on public.gov_invites(member_id);
create index gov_invites_res on public.gov_invites(resolution_id);
create or replace function public.gov_invite_put(p_company uuid, p_body uuid, p_meeting uuid, p_res uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into public.gov_invites(company_id, kind, meeting_id, resolution_id, member_id, sent_by_name)
  select p_company, case when p_res is null then 'meeting' else 'vote' end, case when p_res is null then p_meeting end, p_res, g.id, public.signer_name(p_company) from public.gov_members g
   where g.body_id = p_body and (g.until is null or g.until >= public.riyadh_today()) and (p_res is null or g.role not in ('secretary','observer')) on conflict do nothing;
  get diagnostics n = row_count; return n;
end $$;
-- the meeting's invitation to every member: when it was sent is kept, so the notice given can be proved
create or replace function public.gov_invite_send(p_meeting uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m public.gov_meetings; n int; nd int;
begin
  select * into m from public.gov_meetings where id = p_meeting;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.status <> 'planned' then raise exception 'الدعوة لاجتماع مجدول'; end if;
  n := public.gov_invite_put(m.company_id, m.body_id, m.id, null);
  select notice_days into nd from public.gov_bodies where id = m.body_id;
  return jsonb_build_object('sent', n, 'notice', greatest(floor(extract(epoch from m.at - now()) / 86400), 0), 'required', nd, 'short', nd is not null and m.at < now() + make_interval(days => nd));
end $$;
select public.b7_patch('public.gov_vote_open(uuid, timestamptz)', array['vote_ends = p_ends where id = p_res;', 'vote_ends = p_ends where id = p_res;
  perform public.gov_invite_put(r.company_id, r.body_id, null, r.id);']);
create or replace function public.gov_rsvp_do(p_member uuid, p_invite uuid, p_rsvp text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_rsvp is not null and p_rsvp not in ('yes','remote','no') then raise exception 'اختر الحضور أو الاعتذار'; end if;
  update public.gov_invites set seen_at = coalesce(seen_at, now()), rsvp = coalesce(p_rsvp, rsvp), rsvp_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), rsvp_note), rsvp_at = case when p_rsvp is not null then now() else rsvp_at end
   where id = p_invite and member_id = p_member;
  if not found then raise exception 'الدعوة غير موجودة' using errcode = '42501'; end if;
end $$;
create or replace function public.gov_rsvp(p_invite uuid, p_rsvp text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare mid uuid;
begin
  select g.id into mid from public.gov_invites i join public.gov_members g on g.id = i.member_id where i.id = p_invite and g.user_id = (select auth.uid()) and public.is_member(g.company_id);
  if mid is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.gov_rsvp_do(mid, p_invite, p_rsvp, p_note);
end $$;
create or replace function public.gov_portal_rsvp(p_token text, p_invite uuid, p_rsvp text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
begin perform public.gov_rsvp_do((public.gov_member_by_token(p_token)).id, p_invite, p_rsvp, p_note); end $$;

-- comments of a member on a document of the pack: his own, or shown to the body
create table public.gov_doc_notes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  doc_id uuid not null references public.gov_docs(id) on delete cascade,
  member_id uuid not null references public.gov_members(id) on delete cascade,
  body text not null check (length(btrim(body)) between 1 and 4000),
  shared boolean not null default false,
  at timestamptz not null default now()
);
create index gov_doc_notes_doc on public.gov_doc_notes(doc_id);
create index gov_doc_notes_mem on public.gov_doc_notes(member_id);
create index gov_doc_notes_co on public.gov_doc_notes(company_id);
create or replace function public.gov_note_put(p_member uuid, p_doc uuid, p_body text, p_shared boolean) returns void
language plpgsql security definer set search_path = public as $$
declare g public.gov_members;
begin
  select * into g from public.gov_members where id = p_member;
  if g.id is null or not exists(select 1 from public.gov_docs d join public.gov_meetings m on m.id = d.meeting_id where d.id = p_doc and m.body_id = g.body_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (select count(*) from public.gov_doc_notes where member_id = p_member and at > now() - interval '1 day') >= 200 then raise exception 'تعليقات كثيرة اليوم'; end if;
  insert into public.gov_doc_notes(company_id, doc_id, member_id, body, shared) values (g.company_id, p_doc, p_member, btrim(p_body), coalesce(p_shared, false));
end $$;
create or replace function public.gov_doc_note(p_doc uuid, p_body text, p_shared boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare mid uuid;
begin
  select g.id into mid from public.gov_docs d join public.gov_meetings m on m.id = d.meeting_id join public.gov_members g on g.body_id = m.body_id
   where d.id = p_doc and g.user_id = (select auth.uid()) and public.is_member(g.company_id) and (g.until is null or g.until >= public.riyadh_today()) limit 1;
  if mid is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.gov_note_put(mid, p_doc, p_body, p_shared);
end $$;
create or replace function public.gov_portal_note(p_token text, p_doc uuid, p_body text, p_shared boolean default false) returns void
language plpgsql security definer set search_path = public as $$
begin perform public.gov_note_put((public.gov_member_by_token(p_token)).id, p_doc, p_body, p_shared); end $$;

-- the member's file: seen by the secretariat, the owner and the member himself (never by the other members)
create table public.gov_member_files (
  member_id uuid primary key references public.gov_members(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  category text check (category in ('executive','non_executive','independent')),
  nationality text check (length(nationality) <= 80), id_no text check (length(id_no) <= 30), phone text check (length(phone) <= 40), birth_date date,
  appointed_by text check (length(appointed_by) <= 200), appointed_on date, resolution_id uuid references public.gov_resolutions(id) on delete set null,
  qualifications text check (length(qualifications) <= 3000), experience text check (length(experience) <= 3000), other_boards text check (length(other_boards) <= 3000),
  shares_owned bigint check (shares_owned >= 0), end_reason text check (length(end_reason) <= 500),
  updated_at timestamptz not null default now()
);
create index gov_member_files_co on public.gov_member_files(company_id);
create index gov_member_files_res on public.gov_member_files(resolution_id);
create or replace function public.gov_member_file_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.gov_members g where g.id = new.member_id and g.company_id = new.company_id) or (new.resolution_id is not null and not exists(select 1 from public.gov_resolutions r where r.id = new.resolution_id and r.company_id = new.company_id)) then raise exception 'العضو أو القرار ليس في منشأتك'; end if;
  new.updated_at := now(); return new;
end $$;
create trigger gov_member_file_guard before insert or update on public.gov_member_files for each row execute function public.gov_member_file_guard();
create or replace function public.gov_member_record(p_member uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g public.gov_members;
begin
  select * into g from public.gov_members where id = p_member;
  if not found or not (g.company_id in (select public.gov_read_cos()) or coalesce(g.user_id = (select auth.uid()), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('member', to_jsonb(g) - 'user_id', 'body', (select name from public.gov_bodies where id = g.body_id), 'file', (select to_jsonb(f) from public.gov_member_files f where f.member_id = g.id),
    'bodies', coalesce((select jsonb_agg(jsonb_build_object('body', b.name, 'role', x.role, 'since', x.since, 'until', x.until) order by x.since) from public.gov_members x join public.gov_bodies b on b.id = x.body_id
        where x.company_id = g.company_id and (x.id = g.id or (g.user_id is not null and x.user_id = g.user_id) or (g.employee_id is not null and x.employee_id = g.employee_id) or lower(btrim(x.name)) = lower(btrim(g.name)))), '[]'),
    'attendance', (select jsonb_build_object('meetings', count(*), 'attended', count(*) filter (where a.status in ('present','remote','proxy'))) from public.gov_attendance a where a.member_id = g.id),
    'votes', (select count(*) from public.gov_votes where member_id = g.id), 'signed', (select count(*) from public.gov_minute_acts where member_id = g.id and action = 'sign'),
    'disclosures', coalesce((select jsonb_agg(jsonb_build_object('year', d.year, 'conflict', d.has_conflict, 'at', d.signed_at) order by d.year desc) from public.gov_disclosures d where d.member_id = g.id), '[]'));
end $$;

-- the register of disclosures (CMA Art. 89): the board and the executive management in one place, and a dated link for shareholders
alter table public.grc_sensitive add column if not exists executive boolean not null default false;
create table public.gov_disc_links (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  token_hash text not null unique, year int not null, details boolean not null default false,
  expires_at timestamptz not null, created_by_name text, created_at timestamptz not null default now(), revoked_at timestamptz, opens int not null default 0
);
create index gov_disc_links_co on public.gov_disc_links(company_id);
create or replace function public.gov_exec_set(p_company uuid, p_emp uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (p_company in (select public.gov_cos()) or p_company in (select public.grc_cos('compliance'))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.employees where id = p_emp and company_id = p_company) then raise exception 'الموظف ليس في منشأتك'; end if;
  insert into public.grc_sensitive(company_id, employee_id, reason, executive) values (p_company, p_emp, 'إدارة تنفيذية', p_on) on conflict (company_id, employee_id) do update set executive = p_on;
end $$;
create or replace function public.gov_disc_rows(p_company uuid, p_year int) returns table(grp text, name text, role text, filed boolean, conflict boolean, details text, related text, signed_at timestamptz)
language sql stable security definer set search_path = public as $$
  select 'board', g.name, b.name || ' · ' || g.role, d.id is not null, d.has_conflict, d.details, d.related_parties, d.signed_at
    from public.gov_members g join public.gov_bodies b on b.id = g.body_id and b.active left join public.gov_disclosures d on d.member_id = g.id and d.year = p_year
   where g.company_id = p_company and g.role not in ('secretary','observer') and b.kind in ('board','committee') and (g.until is null or g.until >= make_date(p_year, 1, 1))
  union all
  select 'exec', e.full_name, coalesce(e.job_title, ''), c.id is not null, c.has_conflict, c.details, c.related, c.signed_at
    from public.grc_sensitive s join public.employees e on e.id = s.employee_id left join public.grc_coi c on c.employee_id = e.id and c.year = p_year where s.company_id = p_company and s.executive
$$;
create or replace function public.gov_disc_register(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.gov_read_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('rows', coalesce((select jsonb_agg(to_jsonb(r) order by r.grp, r.name) from public.gov_disc_rows(p_company, p_year) r), '[]'),
    'links', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'year', l.year, 'details', l.details, 'expires', l.expires_at, 'opens', l.opens, 'by', l.created_by_name) order by l.created_at desc) from public.gov_disc_links l where l.company_id = p_company and l.revoked_at is null and l.expires_at > now()), '[]'));
end $$;
create or replace function public.gov_disc_link(p_company uuid, p_year int, p_days int, p_details boolean) returns text
language plpgsql security definer set search_path = public as $$
declare t text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if p_company not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_days, 0) not between 1 and 90 then raise exception 'مدة الرابط من يوم إلى 90 يوما'; end if;
  insert into public.gov_disc_links(company_id, token_hash, year, details, expires_at, created_by_name) values (p_company, encode(sha256(convert_to(t, 'UTF8')), 'hex'), p_year, coalesce(p_details, false), now() + make_interval(days => p_days), public.signer_name(p_company));
  return t;
end $$;
create or replace function public.gov_disc_revoke(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.gov_disc_links set revoked_at = now() where id = p_id and company_id in (select public.gov_cos()) and revoked_at is null;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;
create or replace function public.gov_disc_public(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l public.gov_disc_links;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  update public.gov_disc_links set opens = opens + 1 where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') and revoked_at is null and expires_at > now() returning * into l;
  if not found then raise exception 'الرابط غير صالح أو انتهت مدته'; end if;
  return jsonb_build_object('company', (select name from public.companies where id = l.company_id), 'year', l.year, 'expires', l.expires_at,
    'rows', coalesce((select jsonb_agg(jsonb_build_object('grp', r.grp, 'name', r.name, 'role', r.role, 'filed', r.filed, 'conflict', r.conflict, 'details', case when l.details then r.details end, 'related', case when l.details then r.related end, 'signed_at', r.signed_at) order by r.grp, r.name) from public.gov_disc_rows(l.company_id, l.year) r), '[]'));
end $$;

-- the external member's page: agenda items, invitations, the approved minutes (never a correction in progress), the exact text he signs
create or replace function public.gov_portal_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_members; y int := extract(year from public.riyadh_today())::int;
begin
  m := public.gov_member_by_token(p_token);
  return jsonb_build_object('member', m.name, 'role', m.role, 'id', m.id,
    'company', (select name from public.companies where id = m.company_id), 'body', (select name from public.gov_bodies where id = m.body_id),
    'meetings', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'no', g.no, 'at', g.at, 'status', g.status, 'place', g.place, 'agenda', g.agenda,
        'minutes', case when g.minutes_status in ('circulated','approved') or g.minutes_version = 1 then g.minutes end, 'minutes_status', g.minutes_status,
        'content', case when g.minutes_status = 'circulated' then public.gov_minutes_content(g.id) end,
        'approved', (select v.content from public.gov_minutes_versions v where v.meeting_id = g.id order by v.version desc limit 1),
        'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'seq', i.seq, 'title', i.title, 'kind', i.kind, 'presenter', i.presenter) order by i.seq) from public.gov_agenda_items i where i.meeting_id = g.id), '[]'),
        'invite', (select jsonb_build_object('id', v.id, 'rsvp', v.rsvp) from public.gov_invites v where v.meeting_id = g.id and v.member_id = m.id),
        'my_approved', exists(select 1 from public.gov_minute_acts a where a.meeting_id = g.id and a.member_id = m.id and a.round = g.minutes_round and a.action = 'approve'),
        'my_signed', exists(select 1 from public.gov_minute_acts a where a.meeting_id = g.id and a.member_id = m.id and a.round = g.minutes_round and a.action = 'sign'),
        'docs', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'title', d.title, 'mime', d.mime, 'item', (select i.seq from public.gov_agenda_items i where i.id = d.agenda_id),
             'notes', coalesce((select jsonb_agg(jsonb_build_object('by', gm.name, 'mine', n.member_id = m.id, 'body', n.body, 'shared', n.shared) order by n.at) from public.gov_doc_notes n join public.gov_members gm on gm.id = n.member_id where n.doc_id = d.id and (n.member_id = m.id or n.shared)), '[]'))
             order by (select i.seq from public.gov_agenda_items i where i.id = d.agenda_id) nulls last, d.seq, d.created_at) from public.gov_docs d where d.meeting_id = g.id), '[]')) order by g.at desc)
      from (select * from public.gov_meetings where body_id = m.body_id order by at desc limit 20) g), '[]'),
    'votes', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'text', r.text, 'ends', r.vote_ends,
        'mine', (select v.vote from public.gov_votes v where v.resolution_id = r.id and v.member_id = m.id)) order by r.vote_ends)
      from public.gov_resolutions r where r.body_id = m.body_id and r.vote_status = 'open' and r.vote_ends > now()), '[]'),
    'disclosed', exists(select 1 from public.gov_disclosures d where d.member_id = m.id and d.year = y), 'year', y,
    'evaluations', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'year', e.year, 'questions', e.questions,
        'done', exists(select 1 from public.gov_eval_answers a where a.evaluation_id = e.id and a.member_id = m.id)))
      from public.gov_evaluations e where e.body_id = m.body_id and e.status = 'open'), '[]'));
end $$;
create or replace function public.my_minutes(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'at', m.at, 'body', b.name, 'minutes', m.minutes, 'round', m.minutes_round, 'version', m.minutes_version, 'me', g.name, 'content', public.gov_minutes_content(m.id), 'hash', m.minutes_hash,
      'approved', exists(select 1 from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.round = m.minutes_round and a.action = 'approve'),
      'signed', exists(select 1 from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.round = m.minutes_round and a.action = 'sign')) order by m.at desc)
    from public.gov_members g join public.gov_meetings m on m.body_id = g.body_id join public.gov_bodies b on b.id = m.body_id
   where g.company_id = p_company and g.user_id = (select auth.uid()) and (g.until is null or g.until >= public.riyadh_today()) and m.minutes_status = 'circulated'), '[]');
end $$;

-- ================= 6. risks: reference, causes and consequences, several actions, links; more indicators; the company's own KPI library =================
alter table public.risks add column if not exists no text;
alter table public.risks add column if not exists causes text check (length(causes) <= 4000);
alter table public.risks add column if not exists consequences text check (length(consequences) <= 4000);
alter table public.risks add column if not exists department_id uuid references public.departments(id) on delete set null;
alter table public.risks add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.risks add column if not exists objective_id uuid references public.okr_objectives(id) on delete set null;
create index risks_dept on public.risks(department_id);
create index risks_branch on public.risks(branch_id);
create index risks_obj on public.risks(objective_id);
create or replace function public.risk_ref() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.no is null or btrim(new.no) = '' then new.no := case when tg_op = 'UPDATE' and old.no is not null then old.no else public.next_doc_no(new.company_id, 'RK') end; end if;
  if (new.department_id is not null and not exists(select 1 from public.departments where id = new.department_id and company_id = new.company_id))
     or (new.branch_id is not null and not exists(select 1 from public.branches where id = new.branch_id and company_id = new.company_id))
     or (new.objective_id is not null and not exists(select 1 from public.okr_objectives where id = new.objective_id and company_id = new.company_id)) then raise exception 'الإدارة أو الفرع أو الهدف ليس في منشأتك'; end if;
  return new;
end $$;
create trigger aa_risk_ref before insert or update on public.risks for each row execute function public.risk_ref();
do $$ declare r record; begin
  for r in select id, company_id from public.risks where no is null order by company_id, created_at, id loop update public.risks set no = public.next_doc_no(r.company_id, 'RK') where id = r.id; end loop;
end $$;
create unique index risks_no on public.risks(company_id, no);
create table public.risk_actions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  risk_id uuid not null references public.risks(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 500),
  owner_user uuid, owner_name text check (length(owner_name) <= 150),
  due date, status text not null default 'open' check (status in ('open','in_progress','done','cancelled')),
  note text check (length(note) <= 2000), done_on date, created_at timestamptz not null default now()
);
create index risk_actions_co on public.risk_actions(company_id);
create index risk_actions_risk on public.risk_actions(risk_id);
create index risk_actions_owner on public.risk_actions(owner_user) where owner_user is not null;
-- the single treatment written until now becomes the first action
insert into public.risk_actions(company_id, risk_id, title, owner_name, due) select company_id, id, left(btrim(action), 500), left(owner, 150), due from public.risks where length(btrim(coalesce(action, ''))) >= 3 and status = 'open';
create or replace function public.risk_action_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.risks where id = new.risk_id and company_id = new.company_id) then raise exception 'الخطر ليس في منشأتك'; end if;
  if new.owner_user is not null and not exists(select 1 from public.members where company_id = new.company_id and user_id = new.owner_user) then raise exception 'المسؤول ليس في منشأتك'; end if;
  new.done_on := case when new.status = 'done' then coalesce(new.done_on, public.riyadh_today()) end;
  return new;
end $$;
create trigger risk_action_guard before insert or update on public.risk_actions for each row execute function public.risk_action_guard();
-- the person an action is given to reports on it, without seeing the register
create or replace function public.my_risk_actions(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'title', a.title, 'due', a.due, 'status', a.status, 'note', a.note, 'risk', r.no || ' · ' || r.title) order by a.due nulls last) from public.risk_actions a join public.risks r on r.id = a.risk_id
     where a.company_id = p_company and a.owner_user = (select auth.uid()) and a.status in ('open','in_progress')), '[]');
end $$;
create or replace function public.risk_action_report(p_id uuid, p_status text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_status not in ('open','in_progress','done') then raise exception 'حالة غير صحيحة'; end if;
  update public.risk_actions set status = p_status, note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), note) where id = p_id and owner_user = (select auth.uid()) and company_id in (select public.my_cos());
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;

-- more figures computed from Waad's own records, for the risk indicators and the KPI library
alter table public.grc_kris drop constraint if exists grc_kris_metric_check;
alter table public.grc_kris add constraint grc_kris_metric_check check (metric in ('turnover','saudization','overdue_ar','top_customer','it_overdue','findings_overdue','slow_stock','manual',
  'overdue_ap','cash_months','net_margin','payroll_ratio','sales_growth','absence','docs_expired','contracts_expiring','tickets_open','qc_reject','safety_incidents','risk_actions_late','resolutions_late','capa_late','legal_claims'));
create or replace function public.kri_metric(p_company uuid, p_metric text) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); a numeric; b numeric;
begin
  if p_metric = 'turnover' then
    select count(*) filter (where end_date between td - 365 and td), count(*) filter (where hire_date <= td and (end_date is null or end_date > td)) into a, b
      from public.employees where company_id = p_company;
    return case when coalesce(b, 0) = 0 then 0 else round(100.0 * a / b, 2) end;
  elsif p_metric = 'saudization' then
    select count(*) filter (where is_saudi), count(*) into a, b from public.employees where company_id = p_company and hire_date <= td and (end_date is null or end_date > td);
    return case when coalesce(b, 0) = 0 then 0 else round(100.0 * a / b, 2) end;
  elsif p_metric = 'overdue_ar' then
    return coalesce((select sum(greatest(i.total - public.paid_on(i.id), 0)) from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and i.due_date < td), 0);
  elsif p_metric = 'overdue_ap' then
    return coalesce((select sum(greatest(x.total - coalesce((select sum(y.amount) from public.payments y where y.bill_id = x.id), 0), 0)) from public.purchase_bills x where x.company_id = p_company and x.status = 'posted' and x.due_date < td), 0);
  elsif p_metric = 'top_customer' then
    select max(s), sum(s) into a, b from (select sum(subtotal) s from public.sales_invoices where company_id = p_company and status = 'posted' and date > td - 365 group by party_id) x;
    return case when coalesce(b, 0) = 0 then 0 else round(100.0 * a / b, 2) end;
  elsif p_metric = 'sales_growth' then
    select sum(subtotal) filter (where date > td - 90), sum(subtotal) filter (where date <= td - 365 and date > td - 455) into a, b from public.sales_invoices where company_id = p_company and status = 'posted' and date > td - 455;
    return case when coalesce(b, 0) = 0 then null else round(100.0 * (coalesce(a, 0) - b) / b, 2) end;
  elsif p_metric in ('net_margin','payroll_ratio') then
    select sum(l.credit - l.debit) filter (where ac.type = 'rev'), sum(l.debit - l.credit) filter (where case when p_metric = 'net_margin' then ac.type = 'exp' else ac.code in ('5200','5210') end) into a, b
      from public.journal_lines l join public.journal_entries j on j.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
     where l.company_id = p_company and j.source <> 'closing' and j.date > td - 365 and j.date <= td;
    return case when coalesce(a, 0) <= 0 then null when p_metric = 'net_margin' then round(100.0 * (a - coalesce(b, 0)) / a, 2) else round(100.0 * coalesce(b, 0) / a, 2) end;
  elsif p_metric = 'cash_months' then
    select coalesce(sum(l.debit - l.credit), 0) into a from public.journal_lines l where l.company_id = p_company and l.account_code in ('1110','1120');
    select coalesce(sum(amount), 0) / 3 into b from public.payments where company_id = p_company and direction = 'out' and date > td - 90;
    return case when b <= 0 then null else round(a / b, 2) end;
  elsif p_metric = 'absence' then
    -- absence days marked in the last 30 days against the days attended and absent together
    select count(*) into a from public.absence_marks where company_id = p_company and day > td - 30; select count(*) + a into b from public.attendance where company_id = p_company and day > td - 30;
    return case when coalesce(b, 0) = 0 then 0 else round(100.0 * a / b, 2) end;
  elsif p_metric = 'docs_expired' then
    return (select count(*) from public.employee_documents where company_id = p_company and expiry_date < td) + (select count(*) from public.company_documents where company_id = p_company and expiry_date < td);
  elsif p_metric = 'contracts_expiring' then return (select count(*) from public.agreements where company_id = p_company and status = 'active' and end_date between td and td + 60);
  elsif p_metric = 'tickets_open' then return (select count(*) from public.service_tickets where company_id = p_company and status not in ('resolved','closed'));
  elsif p_metric = 'qc_reject' then
    select sum(qty_rejected), sum(qty_checked) into a, b from public.qc_inspections where company_id = p_company and created_at > now() - interval '90 days';
    return case when coalesce(b, 0) = 0 then 0 else round(100.0 * a / b, 2) end;
  elsif p_metric = 'safety_incidents' then return (select count(*) from public.safety_incidents where company_id = p_company and occurred_on > td - 365);
  elsif p_metric = 'it_overdue' then return (select count(*) from public.it_tickets where company_id = p_company and status in ('open','in_progress','waiting') and due_at < now());
  elsif p_metric = 'findings_overdue' then return (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed' and due < td);
  elsif p_metric = 'risk_actions_late' then return (select count(*) from public.risk_actions where company_id = p_company and status in ('open','in_progress') and due < td);
  elsif p_metric = 'resolutions_late' then return (select count(*) from public.gov_resolutions where company_id = p_company and status in ('open','in_progress') and coalesce(outcome, 'approved') = 'approved' and due < td);
  elsif p_metric = 'capa_late' then return (select count(*) from public.capa where company_id = p_company and status <> 'closed' and due < td);
  elsif p_metric = 'legal_claims' then return (select coalesce(sum(claim_amount), 0) from public.legal_cases where company_id = p_company and status not in ('settled','closed') and our_role = 'defendant');
  elsif p_metric = 'slow_stock' then
    return (select count(*) from (select m.item_id from public.stock_moves m join public.items i on i.id = m.item_id and i.type = 'stock'
       where m.company_id = p_company group by m.item_id having sum(m.qty) > 0 and coalesce(max(m.date) filter (where m.qty < 0), '1900-01-01') < td - 180) x);
  end if;
  return null;
end $$;
revoke all on function public.kri_metric(uuid, text) from public, anon, authenticated;
create or replace function public.kri_refresh(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k public.grc_kris; v numeric; lv text; n int := 0; br int := 0;
begin
  if p_company not in (select public.grc_cos('risk')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for k in select * from public.grc_kris where company_id = p_company and active and metric <> 'manual' loop
    v := public.kri_metric(p_company, k.metric);
    if v is null then continue; end if;   -- nothing to measure yet (no sales, no payments): the indicator keeps its last value
    lv := public.kri_level(v, k.direction, k.warn, k.limit_val);
    insert into public.grc_kri_values(company_id, kri_id, value, level) values (p_company, k.id, v, lv);
    update public.grc_kris set last_value = v, last_level = lv, last_at = now() where id = k.id;
    n := n + 1;
    if lv = 'breach' then br := br + 1;
      if k.risk_id is not null then update public.risks set review_on = least(coalesce(review_on, public.riyadh_today()), public.riyadh_today()) where id = k.risk_id and status = 'open'; end if;
    end if;
  end loop;
  return jsonb_build_object('updated', n, 'breach', br);
end $$;

create table public.kpi_lib (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 3 and 150),
  perspective text not null default 'financial' check (perspective in ('financial','customer','process','people','risk')),
  metric text not null default 'manual', unit text check (length(unit) <= 30),
  direction text not null default 'above' check (direction in ('above','below')),
  target numeric(16,2) not null, warn numeric(16,2),
  objective_id uuid references public.okr_objectives(id) on delete set null,
  owner_user uuid, owner_name text check (length(owner_name) <= 150),
  last_value numeric(16,2), last_at timestamptz,
  active boolean not null default true, created_at timestamptz not null default now()
);
create table public.kpi_values (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kpi_id uuid not null references public.kpi_lib(id) on delete cascade,
  on_date date not null default public.riyadh_today(), value numeric(16,2) not null, target numeric(16,2), by_name text,
  unique (kpi_id, on_date)
);
create index kpi_lib_co on public.kpi_lib(company_id);
create index kpi_lib_obj on public.kpi_lib(objective_id);
create index kpi_values_co on public.kpi_values(company_id);
create or replace function public.kpi_lib_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.objective_id is not null and not exists(select 1 from public.okr_objectives where id = new.objective_id and company_id = new.company_id) then raise exception 'الهدف ليس في منشأتك'; end if;
  if new.metric <> 'manual' and new.metric not in ('turnover','saudization','overdue_ar','top_customer','it_overdue','findings_overdue','slow_stock','overdue_ap','cash_months','net_margin','payroll_ratio','sales_growth','absence','docs_expired','contracts_expiring',
      'tickets_open','qc_reject','safety_incidents','risk_actions_late','resolutions_late','capa_late','legal_claims') then raise exception 'مقياس غير معروف'; end if;
  return new;
end $$;
create trigger kpi_lib_guard before insert or update on public.kpi_lib for each row execute function public.kpi_lib_guard();
create or replace function public.kpi_put(p_id uuid, p_value numeric) returns void
language plpgsql security definer set search_path = public as $$
declare k public.kpi_lib;
begin
  select * into k from public.kpi_lib where id = p_id;
  if not found or not (public.has_role(k.company_id, array['owner','admin']) or coalesce(k.owner_user = (select auth.uid()) and k.company_id in (select public.my_cos()), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k.metric <> 'manual' then raise exception 'هذا المؤشر يُحسب من بيانات وعد'; end if;
  if p_value is null then raise exception 'اكتب القيمة'; end if;
  insert into public.kpi_values(company_id, kpi_id, value, target, by_name) values (k.company_id, k.id, p_value, k.target, public.signer_name(k.company_id)) on conflict (kpi_id, on_date) do update set value = excluded.value, target = excluded.target, by_name = excluded.by_name;
  update public.kpi_lib set last_value = p_value, last_at = now() where id = k.id;
end $$;
create or replace function public.kpi_refresh(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
declare k public.kpi_lib; v numeric; n int := 0;
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for k in select * from public.kpi_lib where company_id = p_company and active and metric <> 'manual' loop
    v := public.kri_metric(p_company, k.metric); if v is null then continue; end if;
    insert into public.kpi_values(company_id, kpi_id, value, target) values (p_company, k.id, v, k.target) on conflict (kpi_id, on_date) do update set value = excluded.value, target = excluded.target;
    update public.kpi_lib set last_value = v, last_at = now() where id = k.id; n := n + 1;
  end loop;
  return n;
end $$;

-- ================= 7. the supplier answers his own questionnaire; obligations from a file =================
create table public.vendor_q (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  vendor_id uuid not null references public.vendor_risk(id) on delete cascade,
  token_hash text not null unique, questions jsonb not null, answers jsonb,
  sent_at timestamptz not null default now(), sent_by_name text, expires_at timestamptz not null,
  submitted_at timestamptz, by_name text check (length(by_name) <= 150), by_title text check (length(by_title) <= 150),
  score int check (score between 0 and 100), status text not null default 'sent' check (status in ('sent','submitted','accepted','returned')), review_note text check (length(review_note) <= 2000)
);
create index vendor_q_co on public.vendor_q(company_id);
create index vendor_q_v on public.vendor_q(vendor_id);
create or replace function public.vendor_q_send(p_vendor uuid, p_questions jsonb, p_days int default 14) returns text
language plpgsql security definer set search_path = public as $$
declare v public.vendor_risk; t text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  select * into v from public.vendor_risk where id = p_vendor;
  if not found or v.company_id not in (select public.grc_cos('risk')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(p_questions) <> 'array' or jsonb_array_length(p_questions) not between 1 and 40 or exists(select 1 from jsonb_array_elements(p_questions) q where jsonb_typeof(q) <> 'string' or length(q #>> '{}') not between 3 and 500) then raise exception 'من سؤال إلى 40 سؤالا'; end if;
  if coalesce(p_days, 0) not between 1 and 60 then raise exception 'مدة الرابط من يوم إلى 60 يوما'; end if;
  update public.vendor_q set expires_at = now() where vendor_id = p_vendor and status in ('sent','returned');   -- one live link per supplier
  insert into public.vendor_q(company_id, vendor_id, token_hash, questions, expires_at, sent_by_name) values (v.company_id, v.id, encode(sha256(convert_to(t, 'UTF8')), 'hex'), p_questions, now() + make_interval(days => p_days), public.signer_name(v.company_id));
  return t;
end $$;
create or replace function public.vendor_q_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare q public.vendor_q;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into q from public.vendor_q where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') and expires_at > now();
  if not found then raise exception 'الرابط غير صالح أو انتهت مدته'; end if;
  return jsonb_build_object('company', (select name from public.companies where id = q.company_id), 'supplier', (select p.name from public.vendor_risk v join public.parties p on p.id = v.party_id where v.id = q.vendor_id), 'questions', q.questions,
    'answers', q.answers, 'status', q.status, 'note', q.review_note, 'expires', q.expires_at);
end $$;
-- each answer: yes / no / na and what supports it; the score is the share of «yes» among the applicable ones
create or replace function public.vendor_q_submit(p_token text, p_answers jsonb, p_name text, p_title text) returns void
language plpgsql security definer set search_path = public as $$
declare q public.vendor_q; y int; n int;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into q from public.vendor_q where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') and expires_at > now() for update;
  if not found then raise exception 'الرابط غير صالح أو انتهت مدته'; end if;
  if q.status not in ('sent','returned') then raise exception 'أُرسلت الإجابات من قبل'; end if;
  if length(btrim(coalesce(p_name, ''))) < 3 then raise exception 'اكتب اسمك وصفتك'; end if;
  if jsonb_typeof(p_answers) <> 'array' or jsonb_array_length(p_answers) <> jsonb_array_length(q.questions) or length(p_answers::text) > 60000
     or exists(select 1 from jsonb_array_elements(p_answers) a where coalesce(a->>'a', '') not in ('yes','no','na') or length(coalesce(a->>'n', '')) > 1000) then raise exception 'أجب عن كل الأسئلة'; end if;
  select count(*) filter (where a->>'a' = 'yes'), count(*) filter (where a->>'a' <> 'na') into y, n from jsonb_array_elements(p_answers) a;
  update public.vendor_q set answers = p_answers, submitted_at = now(), by_name = left(btrim(p_name), 150), by_title = left(nullif(btrim(coalesce(p_title, '')), ''), 150), score = case when n = 0 then 0 else round(100.0 * y / n) end, status = 'submitted' where id = q.id;
end $$;
-- the company reviews: accepted answers become the supplier's assessment, or go back with a note
create or replace function public.vendor_q_decide(p_id uuid, p_ok boolean, p_result text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare q public.vendor_q;
begin
  select * into q from public.vendor_q where id = p_id for update;
  if not found or q.company_id not in (select public.grc_cos('risk')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if q.status <> 'submitted' then raise exception 'لم يرسل المورد إجاباته'; end if;
  if p_ok then
    if p_result not in ('pass','conditional','fail') then raise exception 'اختر النتيجة'; end if;
    insert into public.vendor_assessments(company_id, vendor_id, answers, score, result, note) values (q.company_id, q.vendor_id, q.answers, q.score, p_result, left(concat_ws(' · ', 'إجابات المورد: ' || q.by_name, nullif(btrim(coalesce(p_note, '')), '')), 2000));
    update public.vendor_q set status = 'accepted', review_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  else
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب المطلوب من المورد'; end if;
    update public.vendor_q set status = 'returned', review_note = btrim(p_note), expires_at = greatest(expires_at, now() + interval '14 days') where id = p_id;
  end if;
end $$;
-- obligations imported from a spreadsheet: a row without its official source is refused; a code already there is updated
create or replace function public.obligations_import(p_company uuid, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; i int := 0; ins int := 0; up int := 0; bad jsonb := '[]'; cat text; fr text;
begin
  if p_company not in (select public.grc_cos('compliance')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 1000 then raise exception 'الملف فارغ أو أكبر من 1000 صف'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      cat := coalesce(nullif(btrim(coalesce(r->>'category', '')), ''), 'other'); fr := coalesce(nullif(btrim(coalesce(r->>'frequency', '')), ''), 'annual');
      if length(btrim(coalesce(r->>'title', ''))) < 3 then raise exception 'المتطلب ناقص'; end if;
      if length(btrim(coalesce(r->>'source', ''))) < 2 then raise exception 'المصدر الرسمي ناقص'; end if;
      update public.grc_obligations set title = btrim(r->>'title'), source = btrim(r->>'source'), article = nullif(btrim(coalesce(r->>'article', '')), ''), source_url = nullif(btrim(coalesce(r->>'source_url', '')), ''), regulator = nullif(btrim(coalesce(r->>'regulator', '')), ''),
        requirement = nullif(btrim(coalesce(r->>'requirement', '')), ''), category = cat, frequency = fr, next_due = nullif(btrim(coalesce(r->>'next_due', '')), '')::date, owner_name = nullif(btrim(coalesce(r->>'owner', '')), '')
       where company_id = p_company and code = nullif(btrim(coalesce(r->>'code', '')), '');
      if found then up := up + 1; continue; end if;
      insert into public.grc_obligations(company_id, code, title, source, article, source_url, regulator, requirement, category, frequency, next_due, owner_name)
      values (p_company, nullif(btrim(coalesce(r->>'code', '')), ''), btrim(r->>'title'), btrim(r->>'source'), nullif(btrim(coalesce(r->>'article', '')), ''), nullif(btrim(coalesce(r->>'source_url', '')), ''), nullif(btrim(coalesce(r->>'regulator', '')), ''),
        nullif(btrim(coalesce(r->>'requirement', '')), ''), cat, fr, nullif(btrim(coalesce(r->>'next_due', '')), '')::date, nullif(btrim(coalesce(r->>'owner', '')), ''));
      ins := ins + 1;
    exception when others then bad := bad || jsonb_build_array(jsonb_build_object('row', i, 'error', case when sqlstate = '23514' then 'قيمة غير مقبولة في أحد الأعمدة' when sqlstate like '22%' then 'تاريخ غير صحيح' else sqlerrm end));
    end;
  end loop;
  return jsonb_build_object('added', ins, 'updated', up, 'bad', bad);
end $$;

-- ================= 8. quality: controlled documents, checklists, calibration, corrective actions, cost of quality =================
alter table public.policies add column if not exists doc_type text not null default 'policy' check (doc_type in ('policy','procedure','work_instruction','form','manual'));
alter table public.policies add column if not exists doc_code text check (length(doc_code) <= 40);
alter table public.policies add column if not exists effective_on date;
alter table public.policies add column if not exists withdrawn_on date;
alter table public.policies add column if not exists withdraw_reason text check (length(withdraw_reason) <= 500);
alter table public.policies add column if not exists target_emps uuid[];
create unique index policies_code on public.policies(company_id, doc_code) where doc_code is not null;
create table public.policy_copies (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  policy_id uuid not null references public.policies(id) on delete cascade,
  version int not null, copy_no int not null, holder text not null check (length(btrim(holder)) between 2 and 150), place text check (length(place) <= 150),
  issued_on date not null default public.riyadh_today(), returned_on date, by_name text,
  unique (policy_id, version, copy_no)
);
create index policy_copies_co on public.policy_copies(company_id);
create or replace function public.policy_doc_set(p_policy uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare pl public.policies; em uuid[];
begin
  select * into pl from public.policies where id = p_policy;
  if not found or pl.company_id not in (select public.pol_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  em := array(select x::uuid from jsonb_array_elements_text(coalesce(p->'emps', '[]')) x);
  if exists(select 1 from unnest(em) x where not exists(select 1 from public.employees where id = x and company_id = pl.company_id)) then raise exception 'الموظف ليس في منشأتك'; end if;
  update public.policies set doc_type = coalesce(nullif(p->>'type', ''), doc_type), doc_code = nullif(btrim(coalesce(p->>'code', '')), ''), effective_on = nullif(p->>'effective', '')::date, target_emps = nullif(em, '{}') where id = p_policy;
end $$;
create or replace function public.policy_withdraw(p_policy uuid, p_reason text) returns int
language plpgsql security definer set search_path = public as $$
declare pl public.policies;
begin
  select * into pl from public.policies where id = p_policy for update;
  if not found or pl.company_id not in (select public.pol_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب السحب'; end if;
  update public.policies set active = false, withdrawn_on = public.riyadh_today(), withdraw_reason = btrim(p_reason) where id = p_policy;
  return (select count(*) from public.policy_copies where policy_id = p_policy and returned_on is null);
end $$;
create or replace function public.policy_copy_issue(p_policy uuid, p_holder text, p_place text) returns int
language plpgsql security definer set search_path = public as $$
declare pl public.policies; n int;
begin
  select * into pl from public.policies where id = p_policy for update;
  if not found or pl.company_id not in (select public.pol_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not pl.active then raise exception 'المستند مسحوب'; end if;
  select coalesce(max(copy_no), 0) + 1 into n from public.policy_copies where policy_id = p_policy and version = pl.version;
  insert into public.policy_copies(company_id, policy_id, version, copy_no, holder, place, by_name) values (pl.company_id, p_policy, pl.version, n, btrim(p_holder), nullif(btrim(coalesce(p_place, '')), ''), public.signer_name(pl.company_id));
  return n;
end $$;
create or replace function public.policy_copy_return(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.policy_copies set returned_on = public.riyadh_today() where id = p_id and returned_on is null and company_id in (select public.pol_cos());
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;
-- the distribution list: departments, named employees, or everyone when neither is chosen
select public.b7_patch('public.policy_ack(uuid, jsonb)', array[
  'if coalesce(cardinality(p.target_depts), 0) > 0 and not exists(select 1 from public.employees e where e.id = me and e.department_id = any(p.target_depts)) then',
  'if coalesce(cardinality(p.target_depts), 0) + coalesce(cardinality(p.target_emps), 0) > 0 and not exists(select 1 from public.employees e where e.id = me and (e.department_id = any(coalesce(p.target_depts, ''{}'')) or e.id = any(coalesce(p.target_emps, ''{}'')))) then']);
do $$ begin
  execute replace(replace(pg_get_functiondef('public.policy_ack_stats(uuid)'::regprocedure),
    '(coalesce(cardinality(p.target_depts), 0) = 0 or e.department_id = any(p.target_depts))', '(coalesce(cardinality(p.target_depts), 0) + coalesce(cardinality(p.target_emps), 0) = 0 or e.department_id = any(coalesce(p.target_depts, ''{}'')) or e.id = any(coalesce(p.target_emps, ''{}'')))'),
    '''quiz'', p.quiz is not null,', '''quiz'', p.quiz is not null, ''doc_type'', p.doc_type, ''code'', p.doc_code, ''withdrawn_on'', p.withdrawn_on, ''copies_out'', (select count(*) from public.policy_copies c where c.policy_id = p.id and c.returned_on is null and (c.version < p.version or not p.active)),');
end $$;

create table public.audit_checklists (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 3 and 200), standard text check (length(standard) <= 200),
  items jsonb not null check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) between 1 and 300),
  active boolean not null default true, created_at timestamptz not null default now()
);
create index audit_checklists_co on public.audit_checklists(company_id);
create or replace function public.audit_checklist_apply(p_eng uuid, p_list uuid) returns int
language plpgsql security definer set search_path = public as $$
declare e public.audit_engagements; l public.audit_checklists; s int; n int;
begin
  select * into e from public.audit_engagements where id = p_eng; select * into l from public.audit_checklists where id = p_list;
  if e.id is null or l.id is null or e.company_id <> l.company_id or e.company_id not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if e.status in ('reported','closed') then raise exception 'صدر تقرير المهمة'; end if;
  select coalesce(max(seq), 0) into s from public.audit_steps where engagement_id = p_eng;
  insert into public.audit_steps(company_id, engagement_id, seq, ref, procedure) select e.company_id, p_eng, s + o::int, left(nullif(btrim(coalesce(i->>'ref', '')), ''), 30), left(btrim(i->>'q'), 4000) from jsonb_array_elements(l.items) with ordinality q(i, o) where length(btrim(coalesce(i->>'q', ''))) >= 3;
  get diagnostics n = row_count; return n;
end $$;

create or replace function public.quality_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select x from public.perm_cos('stock') x union select x from public.grc_cos('audit') x union select x from public.role_cos(array['owner','admin']) x
$$;
revoke all on function public.quality_cos() from public, anon;
grant execute on function public.quality_cos() to authenticated;
create table public.calib_devices (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, name text not null check (length(btrim(name)) between 2 and 150), serial text check (length(serial) <= 80), asset_id uuid references public.fixed_assets(id) on delete set null,
  place text check (length(place) <= 150), owner_name text check (length(owner_name) <= 150), measures text check (length(measures) <= 200), unit text check (length(unit) <= 30),
  tolerance numeric(18,6) not null check (tolerance >= 0), every_months int not null default 12 check (every_months between 1 and 120), next_due date,
  status text not null default 'active' check (status in ('active','out','retired')), created_at timestamptz not null default now(), unique (company_id, no)
);
create table public.calib_records (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  device_id uuid not null references public.calib_devices(id) on delete cascade,
  done_on date not null, lab text not null check (length(btrim(lab)) between 2 and 200), cert_no text check (length(cert_no) <= 100),
  error numeric(18,6) not null, tolerance numeric(18,6), result text check (result in ('pass','fail')), note text check (length(note) <= 1000), by_name text,
  file_name text, mime text, data text, size int, path text, created_at timestamptz not null default now()
);
create index calib_devices_co on public.calib_devices(company_id);
create index calib_devices_asset on public.calib_devices(asset_id);
create index calib_records_co on public.calib_records(company_id);
create index calib_records_dev on public.calib_records(device_id, done_on);
create or replace function public.calib_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare d public.calib_devices;
begin
  if tg_table_name = 'calib_devices' then
    if new.asset_id is not null and not exists(select 1 from public.fixed_assets where id = new.asset_id and company_id = new.company_id) then raise exception 'الأصل ليس في منشأتك'; end if;
    if new.no is null or btrim(new.no) = '' then new.no := public.next_doc_no(new.company_id, 'CAL'); end if;
    return new;
  end if;
  if tg_op = 'UPDATE' then
    if (to_jsonb(new) - array['data','path','size']) is distinct from (to_jsonb(old) - array['data','path','size']) then raise exception 'سجل المعايرة لا يُعدّل: أضف سجلا جديدا' using errcode = '42501'; end if;
    return new;
  end if;
  select * into d from public.calib_devices where id = new.device_id and company_id = new.company_id for update;
  if not found then raise exception 'الجهاز ليس في منشأتك'; end if;
  if new.done_on > public.riyadh_today() then raise exception 'تاريخ المعايرة لا يكون قادما'; end if;
  new.tolerance := d.tolerance; new.result := case when abs(new.error) <= d.tolerance then 'pass' else 'fail' end; new.by_name := public.signer_name(new.company_id);
  if not exists(select 1 from public.calib_records where device_id = d.id and done_on > new.done_on) then
    update public.calib_devices set next_due = (new.done_on + make_interval(months => every_months))::date, status = case when status = 'retired' then status when new.result = 'pass' then 'active' else 'out' end where id = d.id;
  end if;
  return new;
end $$;
create trigger calib_guard before insert or update on public.calib_devices for each row execute function public.calib_guard();
create trigger calib_guard before insert or update on public.calib_records for each row execute function public.calib_guard();

create table public.capa (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, title text not null check (length(btrim(title)) between 3 and 200), source text not null default 'other' check (source in ('complaint','inspection','calibration','audit','supplier','other')),
  ticket_id uuid references public.service_tickets(id) on delete set null, inspection_id uuid references public.qc_inspections(id) on delete set null, device_id uuid references public.calib_devices(id) on delete set null, finding_id uuid references public.audit_findings(id) on delete set null,
  root_cause_id uuid references public.cs_root_causes(id) on delete set null,
  problem text check (length(problem) <= 4000), correction text check (length(correction) <= 4000), root_cause text check (length(root_cause) <= 4000), action text check (length(action) <= 4000), effectiveness text check (length(effectiveness) <= 4000),
  owner_emp uuid references public.employees(id) on delete set null, due date, status text not null default 'open' check (status in ('open','action','verify','closed')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), closed_on date, closed_by_name text, unique (company_id, no)
);
create index capa_co on public.capa(company_id, status);
create index capa_ticket on public.capa(ticket_id);
create index capa_insp on public.capa(inspection_id);
create index capa_dev on public.capa(device_id);
create index capa_find on public.capa(finding_id);
create index capa_rc on public.capa(root_cause_id);
create index capa_owner on public.capa(owner_emp);
create or replace function public.capa_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (new.ticket_id is not null and not exists(select 1 from public.service_tickets where id = new.ticket_id and company_id = new.company_id)) or (new.inspection_id is not null and not exists(select 1 from public.qc_inspections where id = new.inspection_id and company_id = new.company_id))
     or (new.device_id is not null and not exists(select 1 from public.calib_devices where id = new.device_id and company_id = new.company_id)) or (new.finding_id is not null and not exists(select 1 from public.audit_findings where id = new.finding_id and company_id = new.company_id))
     or (new.root_cause_id is not null and not exists(select 1 from public.cs_root_causes where id = new.root_cause_id and company_id = new.company_id)) or (new.owner_emp is not null and not exists(select 1 from public.employees where id = new.owner_emp and company_id = new.company_id)) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
  if new.no is null or btrim(new.no) = '' then new.no := public.next_doc_no(new.company_id, 'CA'); end if;
  if new.status in ('verify','closed') and (length(btrim(coalesce(new.root_cause, ''))) < 5 or length(btrim(coalesce(new.action, ''))) < 5) then raise exception 'اكتب السبب الجذري والإجراء التصحيحي أولا'; end if;
  if new.status = 'closed' then
    if length(btrim(coalesce(new.effectiveness, ''))) < 5 then raise exception 'اكتب نتيجة التحقق من فاعلية الإجراء قبل الإغلاق'; end if;
    if tg_op = 'UPDATE' and old.status = 'closed' then new.closed_on := old.closed_on; new.closed_by_name := old.closed_by_name; else new.closed_on := public.riyadh_today(); new.closed_by_name := public.signer_name(new.company_id); end if;
  else new.closed_on := null; new.closed_by_name := null; end if;
  return new;
end $$;
create trigger capa_guard before insert or update on public.capa for each row execute function public.capa_guard();
create table public.quality_costs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  on_date date not null default public.riyadh_today(), kind text not null check (kind in ('prevention','appraisal','internal','external')),
  amount numeric(14,2) not null check (amount > 0), note text not null check (length(btrim(note)) between 2 and 500), by_name text, created_at timestamptz not null default now()
);
create index quality_costs_co on public.quality_costs(company_id, on_date);
-- rejection, complaints and the cost of quality: what Waad can value itself (rejected stock at its average cost, repairs and replacements) plus what
-- the company records. The parts are shown apart, so nobody reads an estimate as a book figure.
create or replace function public.quality_dashboard(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare rej numeric; rma numeric; sales numeric;
begin
  if p_company not in (select public.quality_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 1100 then raise exception 'الفترة غير صحيحة'; end if;
  select coalesce(sum(q.qty_rejected * coalesce(nullif((public.stock_state(i.id)).avg_cost, 0), i.purchase_price, 0)), 0) into rej from public.qc_inspections q join public.items i on i.id = q.item_id where q.company_id = p_company and q.created_at::date between p_from and p_to and q.qty_rejected > 0;
  select coalesce(sum(l.debit - l.credit), 0) into rma from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where l.company_id = p_company and l.account_code = '5130' and j.source <> 'closing' and j.date between p_from and p_to;   -- warranty and repair cost, from the books
  select coalesce(sum(subtotal), 0) into sales from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to;
  return jsonb_build_object('inspections', (select count(*) from public.qc_inspections where company_id = p_company and created_at::date between p_from and p_to),
    'checked', (select coalesce(sum(qty_checked), 0) from public.qc_inspections where company_id = p_company and created_at::date between p_from and p_to), 'rejected', (select coalesce(sum(qty_rejected), 0) from public.qc_inspections where company_id = p_company and created_at::date between p_from and p_to),
    'by_kind', coalesce((select jsonb_agg(jsonb_build_object('kind', k, 'n', n, 'checked', c, 'rejected', r) order by k) from (select ref_kind k, count(*) n, sum(qty_checked) c, sum(qty_rejected) r from public.qc_inspections where company_id = p_company and created_at::date between p_from and p_to group by 1) x), '[]'),
    'months', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'pct', case when c > 0 then round(100 * r / c, 1) else 0 end) order by m) from (select to_char(created_at, 'YYYY-MM') m, sum(qty_checked) c, sum(qty_rejected) r from public.qc_inspections where company_id = p_company and created_at::date between p_from and p_to group by 1) x), '[]'),
    'complaints', (select count(*) from public.service_tickets where company_id = p_company and kind = 'complaint' and created_at::date between p_from and p_to), 'complaints_open', (select count(*) from public.service_tickets where company_id = p_company and kind = 'complaint' and status not in ('resolved','closed')),
    'capa_open', (select count(*) from public.capa where company_id = p_company and status <> 'closed'), 'capa_late', (select count(*) from public.capa where company_id = p_company and status <> 'closed' and due < public.riyadh_today()),
    'calib_late', (select count(*) from public.calib_devices where company_id = p_company and status <> 'retired' and next_due < public.riyadh_today()), 'calib_out', (select count(*) from public.calib_devices where company_id = p_company and status = 'out'),
    'cost', jsonb_build_object('rejected_stock', round(rej, 2), 'repairs', round(rma, 2), 'recorded', coalesce((select jsonb_object_agg(kind, a) from (select kind, sum(amount) a from public.quality_costs where company_id = p_company and on_date between p_from and p_to group by kind) x), '{}')), 'sales', sales);
end $$;
-- customer service sends a complaint to a corrective action and sees its state (not the quality team's other records)
create or replace function public.capa_from_ticket(p_ticket uuid, p_owner uuid default null, p_due date default null) returns text
language plpgsql security definer set search_path = public as $$
declare t public.service_tickets; n text;
begin
  select * into t from public.service_tickets where id = p_ticket;
  if not found or not (t.company_id in (select public.quality_cos()) or coalesce(public.cs_can_ticket(t.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select no into n from public.capa where ticket_id = p_ticket and status <> 'closed' limit 1;
  if n is not null then return n; end if;
  insert into public.capa(company_id, title, source, ticket_id, problem, root_cause_id, owner_emp, due) values (t.company_id, left(t.no || ' · ' || t.subject, 200), 'complaint', t.id, left(t.description, 4000), t.root_cause_id, p_owner, p_due) returning no into n;
  return n;
end $$;
create or replace function public.capa_of_ticket(p_ticket uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t public.service_tickets;
begin
  select * into t from public.service_tickets where id = p_ticket;
  if not found or not (t.company_id in (select public.quality_cos()) or coalesce(public.cs_can_ticket(t.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('no', c.no, 'status', c.status, 'root_cause', c.root_cause, 'action', c.action, 'due', c.due, 'closed_on', c.closed_on) order by c.created_at desc) from public.capa c where c.ticket_id = p_ticket), '[]');
end $$;

-- ================= 9. whistleblowing: a direct route, files, a second person for an exclusion =================
alter table public.grc_settings add column if not exists wb_indep uuid references public.gov_members(id) on delete set null;
alter table public.grc_settings add column if not exists listed boolean not null default false;        -- subject to the CMA governance regulations
alter table public.grc_settings add column if not exists audit_chief uuid;
create index grc_settings_indep on public.grc_settings(wb_indep);
alter table public.wb_cases add column if not exists route text not null default 'handlers' check (route in ('handlers','independent'));
create table public.wb_files (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  case_id uuid not null references public.wb_cases(id) on delete cascade,
  name text not null check (length(name) between 1 and 200), mime text not null, data text not null check (length(data) <= 4300000), on_date date not null default public.riyadh_today()
);
create table public.wb_exclusions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  case_id uuid not null references public.wb_cases(id) on delete cascade,
  user_id uuid not null, user_name text, asked_by uuid not null, asked_by_name text, reason text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')), decided_by_name text, on_date date not null default public.riyadh_today()
);
create index wb_files_case on public.wb_files(case_id);
create index wb_files_co on public.wb_files(company_id);
create index wb_exclusions_case on public.wb_exclusions(case_id);
create index wb_exclusions_co on public.wb_exclusions(company_id);
-- the independent member named by the company: a current «independent» member of the board or a committee who has a Waad account
create or replace function public.wb_indep_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select s.company_id from public.grc_settings s join public.gov_members g on g.id = s.wb_indep and g.company_id = s.company_id
   where g.user_id = (select auth.uid()) and g.role = 'independent' and (g.until is null or g.until >= public.riyadh_today()) and public.is_member(s.company_id) and public.aal_ok()
$$;
revoke all on function public.wb_indep_cos() from public, anon, authenticated;
create or replace function public.wb_sees(p_case uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.wb_cases c where c.id = p_case and not ((select auth.uid()) = any(c.excluded))
    and case c.route when 'independent' then c.company_id in (select public.wb_indep_cos()) else c.company_id in (select public.grc_cos('cases')) end)
$$;
create or replace function public.wb_guard(p_id uuid) returns public.wb_cases
language plpgsql stable security definer set search_path = public as $$
declare c public.wb_cases;
begin
  if not coalesce(public.wb_sees(p_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into c from public.wb_cases where id = p_id; return c;
end $$;
revoke all on function public.wb_sees(uuid), public.wb_guard(uuid) from public, anon, authenticated;
select public.b7_patch('public.wb_inbox(uuid)', array[
  'if p_company not in (select public.grc_cos(''cases'')) then', 'if p_company not in (select public.grc_cos(''cases'') union select public.wb_indep_cos()) then',
  'where c.company_id = p_company and not ((select auth.uid()) = any(c.excluded))', 'where c.company_id = p_company and public.wb_sees(c.id)',
  '''retaliation'', c.retaliation,', '''retaliation'', c.retaliation, ''route'', c.route,']);
select public.b7_patch('public.wb_case(uuid)', array[
  '''excluded_n'', cardinality(c.excluded),', '''excluded_n'', cardinality(c.excluded),
    ''files'', coalesce((select jsonb_agg(jsonb_build_object(''id'', f.id, ''name'', f.name, ''on'', f.on_date) order by f.on_date, f.name) from public.wb_files f where f.case_id = c.id), ''[]''),
    ''exclusions'', coalesce((select jsonb_agg(jsonb_build_object(''id'', x.id, ''name'', x.user_name, ''reason'', x.reason, ''by'', x.asked_by_name, ''status'', x.status, ''mine'', x.asked_by = (select auth.uid()) or x.user_id = (select auth.uid())) order by x.on_date) from public.wb_exclusions x where x.case_id = c.id and x.user_id <> (select auth.uid())), ''[]''),',
  'where t.company_id = c.company_id and t.area = ''cases''', 'where c.route = ''handlers'' and t.company_id = c.company_id and t.area = ''cases''']);
do $$ begin
  execute replace(replace(pg_get_functiondef('public.grc_bell(uuid)'::regprocedure), 'if p_company in (select public.grc_cos(''cases'')) then', 'if p_company in (select public.grc_cos(''cases'') union select public.wb_indep_cos()) then'),
    'not ((select auth.uid()) = any(excluded))', 'public.wb_sees(id)');
end $$;
select public.b7_patch('public.grc_bell(uuid)', array['and not ((select auth.uid()) = any(c.excluded))', 'and public.wb_sees(c.id)']);
select public.b7_patch('public.wb_assign(uuid, uuid)', array['if p_user = any(c.excluded)', 'if c.route = ''independent'' then raise exception ''البلاغ عند العضو المستقل مباشرة''; end if;
  if p_user = any(c.excluded)']);
select public.b7_patch('public.wb_channel(text)', array['''intro'', s.wb_intro,', '''intro'', s.wb_intro, ''direct'', exists(select 1 from public.gov_members g where g.id = s.wb_indep and g.role = ''independent'' and g.user_id is not null and (g.until is null or g.until >= public.riyadh_today())),
    ''handled_by_owner'', not exists(select 1 from public.grc_team t join public.members m on m.company_id = t.company_id and m.user_id = t.user_id where t.company_id = s.company_id and t.area = ''cases''),']);
select public.b7_patch('public.wb_submit(text, jsonb)', array[
  'reporter_type, anonymous, contact_name, contact, due_ack, due_resolve)', 'reporter_type, anonymous, contact_name, contact, due_ack, due_resolve, route)',
  'public.riyadh_today() + s.wb_resolve_days);', 'public.riyadh_today() + s.wb_resolve_days,
    case when coalesce((p->>''direct'')::boolean, false) and (public.wb_channel(p_token)->>''direct'')::boolean then ''independent'' else ''handlers'' end);']);
select public.b7_patch('public.wb_follow(text)', array['''messages'', coalesce(', '''files'', coalesce((select jsonb_agg(f.name order by f.on_date, f.name) from public.wb_files f where f.case_id = c.id), ''[]''),
    ''messages'', coalesce(']);
create or replace function public.wb_attach(p_key text, p_name text, p_mime text, p_data text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_by_key(p_key);
begin
  if c.closed_on is not null then raise exception 'البلاغ مغلق'; end if;
  if coalesce(p_mime, '') not in ('application/pdf','image/jpeg','image/png','image/webp') then raise exception 'المرفق ملف PDF أو صورة'; end if;
  if p_data is null or length(p_data) < 20 or p_data !~ '^[A-Za-z0-9+/=]+$' then raise exception 'الملف غير صحيح'; end if;
  if length(p_data) > 4200000 then raise exception 'الملف أكبر من 3 ميجابايت'; end if;
  if (select count(*) from public.wb_files where case_id = c.id) >= 5 then raise exception 'خمسة ملفات لكل بلاغ على الأكثر'; end if;
  insert into public.wb_files(company_id, case_id, name, mime, data) values (c.company_id, c.id, left(coalesce(nullif(btrim(p_name), ''), 'file'), 200), p_mime, p_data);
end $$;
create or replace function public.wb_file(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f public.wb_files;
begin
  select * into f from public.wb_files where id = p_file;
  if not found or not coalesce(public.wb_sees(f.case_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('name', f.name, 'mime', f.mime, 'data', f.data);
end $$;
-- stepping aside is immediate; setting another handler aside needs a second handler who is neither of the two
drop function public.wb_exclude(uuid, uuid);
create or replace function public.wb_exclude(p_id uuid, p_user uuid default null, p_reason text default null) returns text
language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id); me uuid := (select auth.uid()); ex uuid[];
begin
  if c.route = 'independent' then raise exception 'البلاغ عند العضو المستقل مباشرة'; end if;
  ex := array(select distinct x from unnest(c.excluded || coalesce(p_user, me)) x);
  if not exists(select 1 from public.grc_team t where t.company_id = c.company_id and t.area = 'cases' and not (t.user_id = any(ex))) then raise exception 'لا يبقى من يعالج البلاغ: أضف معالجا آخر أولا'; end if;
  if coalesce(p_user, me) = me then
    update public.wb_cases set excluded = ex, handler_user = nullif(handler_user, me), handler_name = case when handler_user = me then null else handler_name end where id = c.id;
    return 'done';
  end if;
  if not exists(select 1 from public.grc_team where company_id = c.company_id and area = 'cases' and user_id = p_user) then raise exception 'المعالج ليس من فريق البلاغات'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب الاستبعاد'; end if;
  if not exists(select 1 from public.grc_team t where t.company_id = c.company_id and t.area = 'cases' and t.user_id not in (me, p_user) and not (t.user_id = any(c.excluded))) then raise exception 'يلزم معالج ثالث يوافق على الاستبعاد: يضيفه المالك إلى الفريق'; end if;
  insert into public.wb_exclusions(company_id, case_id, user_id, user_name, asked_by, asked_by_name, reason)
  select c.company_id, c.id, p_user, (select name from public.member_names(c.company_id) where user_id = p_user), me, public.signer_name(c.company_id), btrim(p_reason) where not exists(select 1 from public.wb_exclusions where case_id = c.id and user_id = p_user and status = 'pending');
  return 'pending';
end $$;
create or replace function public.wb_exclude_decide(p_id uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$
declare x public.wb_exclusions; c public.wb_cases;
begin
  select * into x from public.wb_exclusions where id = p_id for update;
  if not found or x.status <> 'pending' then raise exception 'غير موجود'; end if;
  c := public.wb_guard(x.case_id);
  if (select auth.uid()) in (x.asked_by, x.user_id) then raise exception 'يوافق على الاستبعاد معالج آخر' using errcode = '42501'; end if;
  update public.wb_exclusions set status = case when p_ok then 'approved' else 'rejected' end, decided_by_name = public.signer_name(x.company_id) where id = x.id;
  if p_ok then update public.wb_cases set excluded = array(select distinct z from unnest(c.excluded || x.user_id) z), handler_user = nullif(handler_user, x.user_id), handler_name = case when handler_user = x.user_id then null else handler_name end where id = c.id; end if;
end $$;
-- who receives the direct route; whether the company is under the CMA regulations; who signs audit reports
create or replace function public.grc_gov_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner']) then raise exception 'للمالك فقط' using errcode = '42501'; end if;
  if nullif(p->>'wb_indep', '') is not null and not exists(select 1 from public.gov_members g join public.gov_bodies b on b.id = g.body_id where g.id = (p->>'wb_indep')::uuid and g.company_id = p_company and g.role = 'independent' and g.user_id is not null and b.kind in ('board','committee')) then
    raise exception 'اختر عضوا مستقلا في المجلس أو لجنة المراجعة له حساب في وعد'; end if;
  if nullif(p->>'audit_chief', '') is not null and not exists(select 1 from public.grc_team where company_id = p_company and area = 'audit' and user_id = (p->>'audit_chief')::uuid) then raise exception 'رئيس التدقيق من فريق التدقيق الداخلي'; end if;
  insert into public.grc_settings(company_id) values (p_company) on conflict do nothing;
  update public.grc_settings set wb_indep = case when p ? 'wb_indep' then nullif(p->>'wb_indep', '')::uuid else wb_indep end, listed = case when p ? 'listed' then coalesce((p->>'listed')::boolean, false) else listed end,
         audit_chief = case when p ? 'audit_chief' then nullif(p->>'audit_chief', '')::uuid else audit_chief end, updated_at = now() where company_id = p_company;
end $$;

-- ================= 10. internal audit: what is issued stays, reports, hours, samples, external findings, the committee's report =================
alter table public.audit_engagements add column if not exists source text not null default 'internal' check (source in ('internal','external_auditor','regulator','quality','other'));
alter table public.audit_engagements add column if not exists source_body text check (length(source_body) <= 200);
alter table public.audit_engagements add column if not exists source_ref text check (length(source_ref) <= 100);
alter table public.audit_engagements add column if not exists opinion text check (opinion in ('satisfactory','needs_improvement','weak','unsatisfactory'));
alter table public.audit_engagements add column if not exists exec_summary text check (length(exec_summary) <= 8000);
alter table public.audit_engagements add column if not exists distribution uuid[];
alter table public.audit_engagements add column if not exists approved_by_name text;
alter table public.audit_engagements add column if not exists approved_at timestamptz;
alter table public.audit_engagements add column if not exists report_hash text;
alter table public.audit_engagements add column if not exists reopen_log jsonb not null default '[]';
create table public.audit_report_versions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.audit_engagements(id) on delete cascade,
  version int not null, content jsonb not null, text_hash text not null, issued_at timestamptz not null default now(), issued_by_name text,
  unique (engagement_id, version)
);
create index audit_report_versions_co on public.audit_report_versions(company_id);
alter table public.audit_evidence add column if not exists size int;
alter table public.audit_evidence add column if not exists path text;
alter table public.audit_evidence drop constraint if exists audit_evidence_data_check;
alter table public.audit_evidence add constraint audit_evidence_data_check check (data is null or length(data) <= 21000000);
update public.audit_evidence set size = (length(data)::bigint * 3 / 4)::int where data is not null and size is null;
create or replace function public.audit_engagement_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare g text := coalesce(current_setting('waad.audit_step', true), '');
begin
  if tg_op = 'DELETE' then
    if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    if old.status in ('reported','closed') or exists(select 1 from public.audit_report_versions where engagement_id = old.id) then raise exception 'صدر تقرير المهمة: لا تُحذف'; end if;
    return old;
  end if;
  if new.plan_item_id is not null and not exists(select 1 from public.audit_plan_items i where i.id = new.plan_item_id and i.company_id = new.company_id) then raise exception 'بند الخطة ليس في منشأتك'; end if;
  if tg_op = 'UPDATE' and old.status in ('reported','closed') and g <> 'reopen' then
    if new.status not in ('reported','closed') then raise exception 'صدر تقرير المهمة: تُعاد بفتحها بسبب مكتوب من زر «إعادة فتح المهمة»'; end if;
    if (new.title, new.area, new.scope, new.conclusion, new.opinion, new.exec_summary, new.report_on, new.report_hash, new.approved_by_name, new.approved_at, new.source, new.source_body) is distinct from (old.title, old.area, old.scope, old.conclusion, old.opinion, old.exec_summary, old.report_on, old.report_hash, old.approved_by_name, old.approved_at, old.source, old.source_body) then
      raise exception 'صدر تقرير المهمة: لا يُعدّل محتواه بعد الإصدار'; end if;
  end if;
  if new.status in ('reported','closed') and (tg_op = 'INSERT' or old.status not in ('reported','closed')) then
    if g <> 'issue' and new.source = 'internal' then raise exception 'يصدر التقرير من زر «إصدار التقرير» بعد الرأي والملخص'; end if;
    new.report_on := coalesce(new.report_on, public.riyadh_today()); end if;
  return new;
end $$;
-- working papers, samples and evidence of an issued report are kept as they were (CMA Art. 76 for listed companies; the same for everyone)
create or replace function public.audit_keep() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end; n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end; j jsonb := coalesce(o, n); eng uuid; fid uuid; st text;
begin
  if tg_op = 'DELETE' and (public.purging() or not exists(select 1 from public.companies where id = (o->>'company_id')::uuid)) then return old; end if;
  if tg_op = 'UPDATE' and tg_table_name = 'audit_evidence' and (n - array['data','path','size']) = (o - array['data','path','size']) then return new; end if;
  fid := nullif(j->>'finding_id', '')::uuid; eng := coalesce(nullif(j->>'engagement_id', '')::uuid, (select engagement_id from public.audit_findings where id = fid));
  select status into st from public.audit_engagements where id = eng;
  if st in ('reported','closed') and not (tg_op = 'INSERT' and fid is not null and exists(select 1 from public.audit_findings where id = fid and status <> 'closed')) then
    raise exception 'صدر تقرير المهمة: أوراق العمل والعينات والأدلة محفوظة لا تُعدّل ولا تُحذف' using errcode = '42501'; end if;
  if tg_op = 'DELETE' then return old; end if; return new;
end $$;
create trigger ab_audit_keep before insert or update or delete on public.audit_evidence for each row execute function public.audit_keep();
create trigger ab_audit_keep before insert or update or delete on public.audit_steps for each row execute function public.audit_keep();
create trigger ab_audit_keep before insert or update or delete on public.audit_samples for each row execute function public.audit_keep();
create or replace function public.audit_report_issue(p_eng uuid, p_opinion text, p_summary text, p_dist uuid[] default '{}') returns text
language plpgsql security definer set search_path = public as $$
declare e public.audit_engagements; ch uuid; ct jsonb; h text; v int;
begin
  select * into e from public.audit_engagements where id = p_eng for update;
  if not found or e.company_id not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if e.status in ('reported','closed') then raise exception 'صدر تقرير المهمة'; end if;
  select audit_chief into ch from public.grc_settings where company_id = e.company_id;
  if ch is not null and ch <> (select auth.uid()) then raise exception 'يعتمد التقرير ويصدره رئيس التدقيق' using errcode = '42501'; end if;
  if p_opinion is null or p_opinion not in ('satisfactory','needs_improvement','weak','unsatisfactory') then raise exception 'اختر الرأي العام'; end if;
  if length(btrim(coalesce(p_summary, ''))) < 20 then raise exception 'اكتب الملخص التنفيذي'; end if;
  if exists(select 1 from unnest(coalesce(p_dist, '{}')) u where not exists(select 1 from public.members where company_id = e.company_id and user_id = u)) then raise exception 'المستلم ليس في منشأتك'; end if;
  ct := jsonb_build_object('title', e.title, 'area', e.area, 'scope', e.scope, 'auditor', e.auditor, 'opinion', p_opinion, 'summary', btrim(p_summary), 'conclusion', e.conclusion, 'on', public.riyadh_today(),
    'findings', coalesce((select jsonb_agg(jsonb_build_object('title', f.title, 'rating', f.rating, 'detail', f.detail, 'recommendation', f.recommendation, 'response', f.response, 'action_plan', f.action_plan, 'due', f.due, 'owner', coalesce((select name from public.member_names(e.company_id) where user_id = f.owner_user), f.owner)) order by f.created_at) from public.audit_findings f where f.engagement_id = e.id), '[]'),
    'steps', (select count(*) from public.audit_steps where engagement_id = e.id), 'samples', (select count(*) from public.audit_samples where engagement_id = e.id));
  h := public.gov_minutes_sha(ct);
  select coalesce(max(version), 0) + 1 into v from public.audit_report_versions where engagement_id = e.id;
  insert into public.audit_report_versions(company_id, engagement_id, version, content, text_hash, issued_by_name) values (e.company_id, e.id, v, ct, h, public.signer_name(e.company_id));
  perform set_config('waad.audit_step', 'issue', true);
  update public.audit_engagements set status = 'reported', opinion = p_opinion, exec_summary = btrim(p_summary), distribution = nullif(p_dist, '{}'), approved_by_name = public.signer_name(e.company_id), approved_at = now(), report_hash = h, report_on = public.riyadh_today() where id = p_eng;
  perform set_config('waad.audit_step', '', true);
  return h;
end $$;
create or replace function public.audit_reopen(p_eng uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare e public.audit_engagements; ch uuid;
begin
  select * into e from public.audit_engagements where id = p_eng for update;
  if not found or e.company_id not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select audit_chief into ch from public.grc_settings where company_id = e.company_id;
  if ch is not null and ch <> (select auth.uid()) then raise exception 'يعيد فتح المهمة رئيس التدقيق' using errcode = '42501'; end if;
  if e.status not in ('reported','closed') then raise exception 'المهمة مفتوحة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'اكتب سبب إعادة الفتح'; end if;
  perform set_config('waad.audit_step', 'reopen', true);
  update public.audit_engagements set status = 'fieldwork', approved_by_name = null, approved_at = null, report_hash = null, reopen_log = reopen_log || jsonb_build_array(jsonb_build_object('at', now(), 'by', public.signer_name(e.company_id), 'reason', btrim(p_reason))) where id = p_eng;
  perform set_config('waad.audit_step', '', true);
end $$;
-- the people an issued report was sent to read it (nothing else of the file)
create or replace function public.my_audit_reports(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'on', e.report_on, 'by', e.approved_by_name, 'hash', e.report_hash, 'content', (select v.content from public.audit_report_versions v where v.engagement_id = e.id order by v.version desc limit 1)) order by e.report_on desc)
    from public.audit_engagements e where e.company_id = p_company and e.status in ('reported','closed') and (select auth.uid()) = any(e.distribution)), '[]');
end $$;

create table public.audit_time (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.audit_engagements(id) on delete cascade,
  user_id uuid not null default auth.uid(), on_date date not null default public.riyadh_today(), hours numeric(5,2) not null check (hours > 0 and hours <= 24), note text check (length(note) <= 500), created_at timestamptz not null default now()
);
create table public.audit_capacity (
  company_id uuid not null references public.companies(id) on delete cascade, user_id uuid not null, year int not null check (year between 2000 and 2100), hours numeric(8,1) not null check (hours >= 0), primary key (company_id, user_id, year)
);
create index audit_time_co on public.audit_time(company_id, on_date);
create index audit_time_eng on public.audit_time(engagement_id);
create or replace function public.audit_time_sum() returns trigger language plpgsql security definer set search_path = public as $$
declare e uuid := coalesce(new.engagement_id, old.engagement_id);
begin
  if tg_op <> 'DELETE' then
    if not exists(select 1 from public.audit_engagements where id = new.engagement_id and company_id = new.company_id) then raise exception 'المهمة ليست في منشأتك'; end if;
    if not exists(select 1 from public.members where company_id = new.company_id and user_id = new.user_id) then raise exception 'المستخدم ليس في منشأتك'; end if;
  end if;
  update public.audit_engagements set actual_hours = (select sum(hours) from public.audit_time where engagement_id = e) where id = e;
  return null;
end $$;
create trigger audit_time_sum after insert or update or delete on public.audit_time for each row execute function public.audit_time_sum();
create or replace function public.audit_hours(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.grc_cos('read')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', u.user_id, 'name', (select name from public.member_names(p_company) n where n.user_id = u.user_id), 'capacity', c.hours, 'spent', coalesce(t.h, 0), 'jobs', coalesce(t.n, 0)) order by coalesce(t.h, 0) desc)
    from (select user_id from public.grc_team where company_id = p_company and area = 'audit' union select user_id from public.audit_time where company_id = p_company and extract(year from on_date) = p_year union select user_id from public.audit_capacity where company_id = p_company and year = p_year) u
    left join public.audit_capacity c on c.company_id = p_company and c.user_id = u.user_id and c.year = p_year
    left join (select user_id, sum(hours) h, count(distinct engagement_id) n from public.audit_time where company_id = p_company and extract(year from on_date) = p_year group by 1) t on t.user_id = u.user_id), '[]');
end $$;

-- samples that can be drawn again: the seed is kept; by number (each item equal) or by value (each riyal equal, large items always in)
create table public.audit_sample_draws (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.audit_engagements(id) on delete cascade,
  step_id uuid references public.audit_steps(id) on delete set null,
  source text not null, date_from date not null, date_to date not null, min_amount numeric(16,2) not null default 0, method text not null check (method in ('random','value')),
  n int not null, seed text not null, pop_n int not null, pop_value numeric(18,2) not null, interval_value numeric(18,4), picked uuid[] not null, drawn_by_name text, drawn_at timestamptz not null default clock_timestamp()
);
create index audit_sample_draws_co on public.audit_sample_draws(company_id);
create index audit_sample_draws_eng on public.audit_sample_draws(engagement_id);
create index audit_sample_draws_step on public.audit_sample_draws(step_id);
alter table public.audit_samples add column if not exists draw_id uuid references public.audit_sample_draws(id) on delete set null;
create index audit_samples_draw on public.audit_samples(draw_id);
-- the usual attribute-sampling sizes: no error expected → ln(1 − confidence) / ln(1 − tolerable); otherwise the smallest n for which the chance of
-- seeing no more than k = ceil(n × expected) errors, were the true rate the tolerable one, is at most 1 − confidence (binomial). Corrected for a small
-- population. Pure; percentages. Over 2,000 items the two rates are too close to test by a sample.
create or replace function public.audit_sample_size(p_pop int, p_conf numeric, p_tol numeric, p_exp numeric default 0) returns int language plpgsql immutable set search_path = public as $$
declare e float8 := coalesce(p_exp, 0) / 100; t float8 := p_tol / 100; a float8 := 1 - p_conf / 100; n float8; m int := 0; k int; lt float8; c float8;
begin
  if p_conf is null or p_conf not in (90, 95, 99) then raise exception 'درجة الثقة 90 أو 95 أو 99'; end if;
  if p_pop is null or p_pop < 1 or p_tol is null or p_tol <= 0 or p_tol >= 100 or e < 0 or e >= t then raise exception 'الخطأ المقبول أكبر من المتوقع، وبين 0 و100'; end if;
  if e = 0 then n := ln(a) / ln(1 - t);
  else
    loop
      m := m + 1; if m > 2000 then raise exception 'الفرق بين الخطأ المقبول والمتوقع صغير جدا للاختبار بعينة'; end if;
      k := ceil(m * e - 1e-9)::int; lt := m * ln(1 - t); c := case when lt > -700 then exp(lt) else 0 end;
      for i in 1..k loop lt := lt + ln((m - i + 1)::float8 / i) + ln(t / (1 - t)); if lt > -700 then c := c + exp(lt); end if; end loop;
      exit when c <= a;
    end loop;
    n := m;
  end if;
  return least(p_pop, greatest(1, ceil(n / (1 + (n - 1) / p_pop) - 1e-9)::int));
end $$;
create or replace function public.audit_pop(p_company uuid, p_source text, p_from date, p_to date, p_min numeric, p_skip uuid[]) returns table(id uuid, no text, on_date date, amount numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if p_source = 'sales_invoices' then return query select i.id, i.no, i.date, i.total from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and i.date between p_from and p_to and i.total >= coalesce(p_min, 0) and not (i.id = any(p_skip));
  elsif p_source = 'purchase_bills' then return query select b.id, b.no, b.date, b.total from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.date between p_from and p_to and b.total >= coalesce(p_min, 0) and not (b.id = any(p_skip));
  elsif p_source = 'payments' then return query select y.id, y.no, y.date, y.amount from public.payments y where y.company_id = p_company and y.date between p_from and p_to and y.amount >= coalesce(p_min, 0) and not (y.id = any(p_skip));
  elsif p_source = 'journal_entries' then return query select j.id, j.no, j.date, x.a from public.journal_entries j cross join lateral (select coalesce(sum(l.debit), 0) a from public.journal_lines l where l.entry_id = j.id) x where j.company_id = p_company and j.date between p_from and p_to and x.a >= coalesce(p_min, 0) and not (j.id = any(p_skip));
  else raise exception 'مصدر غير صحيح'; end if;
end $$;
create or replace function public.audit_pick(p_company uuid, p_source text, p_from date, p_to date, p_min numeric, p_skip uuid[], p_method text, p_n int, p_seed text) returns table(id uuid, no text, on_date date, amount numeric)
language sql stable security definer set search_path = public as $$
  with p as materialized (select * from public.audit_pop(p_company, p_source, p_from, p_to, p_min, p_skip)),
  o as (select p.*, sum(amount) over (order by md5(p_seed || p.id::text), p.id) c, sum(amount) over () t from p where p_method = 'value' and amount > 0),
  v as (select t / p_n step, t / p_n * ((('x' || substr(md5(p_seed), 1, 8))::bit(32)::bigint % 1000000 + 1)::numeric / 1000001) start from o limit 1)
  (select id, no, on_date, amount from p where p_method = 'random' order by md5(p_seed || id::text), id limit p_n)
  union all
  select o.id, o.no, o.on_date, o.amount from o, v where ceil((o.c - v.start) / v.step) > ceil((o.c - o.amount - v.start) / v.step)
$$;
drop function public.audit_sample_draw(uuid, text, date, date, int, numeric, uuid);
create or replace function public.audit_sample_draw(p_eng uuid, p_source text, p_from date, p_to date, p_n int, p_min numeric default 0, p_step uuid default null, p_method text default 'random', p_seed text default null) returns int
language plpgsql security definer set search_path = public as $$
declare e public.audit_engagements; sk uuid[]; sd text := coalesce(nullif(btrim(coalesce(p_seed, '')), ''), substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)); d uuid; k int; pn int; pv numeric;
begin
  select * into e from public.audit_engagements where id = p_eng;
  if not found or e.company_id not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if e.company_id not in (select public.unscoped_cos()) then raise exception 'سحب العينات يحتاج صلاحية على كل الفروع' using errcode = '42501'; end if;
  if e.status in ('reported','closed') then raise exception 'صدر تقرير المهمة'; end if;
  if p_n is null or p_n not between 1 and 500 then raise exception 'حجم العينة من 1 إلى 500'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'حدد الفترة'; end if;
  if p_method not in ('random','value') then raise exception 'طريقة غير صحيحة'; end if;
  if length(sd) > 60 then raise exception 'البذرة 60 حرفا على الأكثر'; end if;
  if p_step is not null and not exists(select 1 from public.audit_steps where id = p_step and engagement_id = p_eng) then raise exception 'ورقة العمل ليست في هذه المهمة'; end if;
  sk := array(select ref_id from public.audit_samples where engagement_id = p_eng and source = p_source);
  select count(*), coalesce(sum(greatest(amount, 0)), 0) into pn, pv from public.audit_pop(e.company_id, p_source, p_from, p_to, p_min, sk);
  insert into public.audit_sample_draws(company_id, engagement_id, step_id, source, date_from, date_to, min_amount, method, n, seed, pop_n, pop_value, interval_value, picked, drawn_by_name)
  values (e.company_id, p_eng, p_step, p_source, p_from, p_to, coalesce(p_min, 0), p_method, p_n, sd, pn, pv, case when p_method = 'value' and pv > 0 then round(pv / p_n, 4) end,
    array(select x.id from public.audit_pick(e.company_id, p_source, p_from, p_to, p_min, sk, p_method, p_n, sd) x), public.signer_name(e.company_id)) returning id into d;
  insert into public.audit_samples(company_id, engagement_id, step_id, source, ref_id, ref_no, ref_date, amount, draw_id)
  select e.company_id, p_eng, p_step, p_source, x.id, x.no, x.on_date, x.amount, d from public.audit_pick(e.company_id, p_source, p_from, p_to, p_min, sk, p_method, p_n, sd) x;
  get diagnostics k = row_count; return k;
end $$;
-- the same draw again from its seed: the same items, unless the records changed since
create or replace function public.audit_sample_check(p_draw uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d public.audit_sample_draws; sk uuid[]; now_ uuid[];
begin
  select * into d from public.audit_sample_draws where id = p_draw;
  if not found or d.company_id not in (select public.grc_cos('read')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sk := coalesce((select array_agg(x) from public.audit_sample_draws z, unnest(z.picked) x where z.engagement_id = d.engagement_id and z.source = d.source and z.drawn_at < d.drawn_at), '{}')
        || array(select ref_id from public.audit_samples where engagement_id = d.engagement_id and source = d.source and draw_id is null);
  now_ := array(select x.id from public.audit_pick(d.company_id, d.source, d.date_from, d.date_to, d.min_amount, sk, d.method, d.n, d.seed) x);
  return jsonb_build_object('same', (select count(*) from unnest(d.picked) x where x = any(now_)), 'picked', cardinality(d.picked), 'match', d.picked <@ now_ and now_ <@ d.picked);
end $$;

-- every open finding in one register, whatever its source
create or replace function public.findings_register(p_company uuid, p_open boolean default true) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.grc_cos('read')) and p_company not in (select public.gov_read_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'engagement', e.id, 'title', f.title, 'rating', f.rating, 'source', e.source, 'body', e.source_body, 'ref', e.source_ref, 'job', e.title, 'area', e.area, 'status', f.status, 'due', f.due, 'orig_due', f.orig_due,
      'owner', coalesce((select name from public.member_names(p_company) n where n.user_id = f.owner_user), f.owner), 'plan', f.action_plan, 'late', case when f.status <> 'closed' and f.due < public.riyadh_today() then public.riyadh_today() - f.due end) order by case f.rating when 'high' then 1 when 'medium' then 2 else 3 end, f.due nulls last)
    from public.audit_findings f join public.audit_engagements e on e.id = f.engagement_id where f.company_id = p_company and (not coalesce(p_open, true) or f.status <> 'closed')), '[]');
end $$;

-- the plan of a company under the CMA regulations is approved by the audit committee's recorded decision (Art. 74), and changing an approved plan
-- asks for a new one
alter table public.audit_plans add column if not exists resolution_id uuid references public.gov_resolutions(id) on delete set null;
create index audit_plans_res on public.audit_plans(resolution_id);
drop function public.audit_plan_approve(uuid, text);
create or replace function public.audit_plan_approve(p_plan uuid, p_body text default null, p_resolution uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare p public.audit_plans; ls boolean;
begin
  select * into p from public.audit_plans where id = p_plan;
  if not found or not (public.has_role(p.company_id, array['owner']) or p.company_id in (select public.gov_cos())) then raise exception 'يعتمد الخطة المالك أو لجنة المراجعة عبر أمانة المجلس' using errcode = '42501'; end if;
  if not exists(select 1 from public.audit_plan_items where plan_id = p_plan) then raise exception 'أضف بنود الخطة أولا'; end if;
  select listed into ls from public.grc_settings where company_id = p.company_id;
  if coalesce(ls, false) and p_resolution is null then raise exception 'المنشأة خاضعة للائحة حوكمة الشركات: تُعتمد الخطة بقرار مسجل من لجنة المراجعة'; end if;
  if p_resolution is not null and not exists(select 1 from public.gov_resolutions r join public.gov_bodies b on b.id = r.body_id where r.id = p_resolution and r.company_id = p.company_id and r.outcome = 'approved' and b.kind = 'committee') then raise exception 'اختر قرارا مُقرّا من لجنة'; end if;
  update public.audit_plans set status = 'approved', approved_by_name = public.signer_name(p.company_id), approved_on = public.riyadh_today(), resolution_id = p_resolution,
         approved_body = coalesce(nullif(btrim(coalesce(p_body, '')), ''), approved_body) where id = p_plan;
end $$;
create or replace function public.audit_plan_touch() returns trigger language plpgsql security definer set search_path = public as $$
declare p uuid := coalesce(new.plan_id, old.plan_id);
begin
  update public.audit_plans a set status = 'submitted', approved_by_name = null, approved_on = null, resolution_id = null where a.id = p and a.status = 'approved' and exists(select 1 from public.grc_settings s where s.company_id = a.company_id and s.listed);
  return null;
end $$;
create trigger audit_plan_touch after insert or update or delete on public.audit_plan_items for each row execute function public.audit_plan_touch();

-- the audit committee's written report: quarterly (assessment of internal control and the six subjects of Art. 75/c) and yearly (work done against
-- the approved plan with the reason of each difference). Waad fills the figures; the auditors write the assessment.
create table public.audit_reports (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('quarterly','annual')), year int not null check (year between 2000 and 2100), quarter int check (quarter between 1 and 4),
  body_id uuid references public.gov_bodies(id) on delete set null,
  sections jsonb not null default '{}', figures jsonb, status text not null default 'draft' check (status in ('draft','issued')),
  text_hash text, issued_at timestamptz, issued_by_name text, created_at timestamptz not null default now(),
  check ((kind = 'annual') = (quarter is null))
);
create unique index audit_reports_one on public.audit_reports(company_id, kind, year, coalesce(quarter, 0));
create index audit_reports_body on public.audit_reports(body_id);
create or replace function public.audit_report_figures(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare y int := extract(year from p_from)::int;
begin
  if p_company not in (select public.grc_cos('read')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('from', p_from, 'to', p_to,
    'reports', coalesce((select jsonb_agg(jsonb_build_object('title', e.title, 'area', e.area, 'opinion', e.opinion, 'on', e.report_on) order by e.report_on) from public.audit_engagements e where e.company_id = p_company and e.source = 'internal' and e.report_on between p_from and p_to and e.status in ('reported','closed')), '[]'),
    'found', (select count(*) from public.audit_findings where company_id = p_company and created_at::date between p_from and p_to), 'closed', (select count(*) from public.audit_findings where company_id = p_company and closed_on between p_from and p_to),
    'open', (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed'), 'late', (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed' and due < p_to),
    'by_area', coalesce((select jsonb_agg(jsonb_build_object('area', a, 'open', o, 'late', l, 'closed', c) order by o desc) from (select coalesce(nullif(e.area, ''), '—') a, count(*) filter (where f.status <> 'closed') o, count(*) filter (where f.status <> 'closed' and f.due < p_to) l, count(*) filter (where f.closed_on between p_from and p_to) c
        from public.audit_findings f join public.audit_engagements e on e.id = f.engagement_id where f.company_id = p_company group by 1) x), '[]'),
    'late_list', coalesce((select jsonb_agg(jsonb_build_object('title', f.title, 'due', f.due, 'why', f.ext_reason)) from (select * from public.audit_findings where company_id = p_company and status <> 'closed' and due < p_to order by due limit 30) f), '[]'),
    'controls', (select jsonb_build_object('tested', count(*), 'ineffective', count(*) filter (where result = 'ineffective'), 'partial', count(*) filter (where result = 'partial')) from public.grc_control_tests where company_id = p_company and tested_on between p_from and p_to),
    'risks', (select jsonb_build_object('open', count(*) filter (where status = 'open'), 'new', count(*) filter (where created_at::date between p_from and p_to), 'over', (select count(*) from public.risk_over_appetite(p_company))) from public.risks where company_id = p_company),
    'kri', (select count(*) from public.grc_kri_values where company_id = p_company and level = 'breach' and at::date between p_from and p_to),
    'plan', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'title', i.title, 'quarter', i.quarter, 'planned', i.planned_hours, 'actual', e.actual_hours, 'status', e.status) order by i.quarter nulls last, i.title) from public.audit_plans p join public.audit_plan_items i on i.plan_id = p.id left join public.audit_engagements e on e.plan_item_id = i.id where p.company_id = p_company and p.year = y), '[]'),
    'unplanned', (select count(*) from public.audit_engagements where company_id = p_company and source = 'internal' and plan_item_id is null and extract(year from coalesce(report_on, planned_on, created_at::date)) = y),
    'universe_uncovered', coalesce((select jsonb_agg(u.name order by u.name) from public.audit_universe u where u.company_id = p_company and u.active and not exists(select 1 from public.audit_plan_items i join public.audit_plans p on p.id = i.plan_id where p.year = y and i.universe_id = u.id)), '[]'),
    'notified', (select count(*) from public.gov_agenda_items a join public.gov_meetings m on m.id = a.meeting_id where m.company_id = p_company and m.status = 'held' and m.at::date between p_from and p_to and a.title ~ '(رقاب|مخاطر|تدقيق|مراجعة)'));
end $$;
create or replace function public.audit_committee_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.audit_reports; v uuid := p_id; y int := (p->>'year')::int; q int := nullif(p->>'quarter', '')::int; bd uuid := nullif(p->>'body', '')::uuid; f date; t date;
begin
  if p_company not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if bd is not null and not exists(select 1 from public.gov_bodies where id = bd and company_id = p_company) then raise exception 'اللجنة ليست في منشأتك'; end if;
  if jsonb_typeof(coalesce(p->'sections', '{}')) <> 'object' or length((p->'sections')::text) > 80000 then raise exception 'النص طويل'; end if;
  if v is null then
    f := case when q is null then make_date(y, 1, 1) else make_date(y, q * 3 - 2, 1) end; t := case when q is null then make_date(y, 12, 31) else (make_date(y, q * 3 - 2, 1) + interval '3 months - 1 day')::date end;
    insert into public.audit_reports(company_id, kind, year, quarter, body_id, sections, figures) values (p_company, case when q is null then 'annual' else 'quarterly' end, y, q, bd, coalesce(p->'sections', '{}'), public.audit_report_figures(p_company, f, t)) returning id into v;
    return v;
  end if;
  select * into r from public.audit_reports where id = v and company_id = p_company for update;
  if not found then raise exception 'التقرير غير موجود'; end if;
  if r.status = 'issued' then raise exception 'صدر التقرير: لا يُعدّل'; end if;
  f := case when r.quarter is null then make_date(r.year, 1, 1) else make_date(r.year, r.quarter * 3 - 2, 1) end; t := case when r.quarter is null then make_date(r.year, 12, 31) else (make_date(r.year, r.quarter * 3 - 2, 1) + interval '3 months - 1 day')::date end;
  update public.audit_reports set sections = coalesce(p->'sections', sections), body_id = bd, figures = public.audit_report_figures(p_company, f, t) where id = v;
  return v;
end $$;
create or replace function public.audit_committee_issue(p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare r public.audit_reports; k text; ch uuid; h text; need text[];
begin
  select * into r from public.audit_reports where id = p_id for update;
  if not found or r.company_id not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status = 'issued' then raise exception 'صدر التقرير'; end if;
  select audit_chief into ch from public.grc_settings where company_id = r.company_id;
  if ch is not null and ch <> (select auth.uid()) then raise exception 'يعتمد التقرير ويصدره رئيس التدقيق' using errcode = '42501'; end if;
  need := case r.kind when 'quarterly' then array['control','s1','s2','s3','s4','s5','s6'] else array['done'] end;
  foreach k in array need loop if length(btrim(coalesce(r.sections->>k, ''))) < 10 then raise exception 'أكمل أقسام التقرير قبل إصداره'; end if; end loop;
  if r.kind = 'annual' and exists(select 1 from jsonb_array_elements(r.figures->'plan') i where coalesce(i->>'status', '') not in ('reported','closed') and length(btrim(coalesce(r.sections->'why'->>(i->>'id'), ''))) < 5) then raise exception 'اكتب سبب كل بند لم يكتمل من الخطة'; end if;
  h := public.gov_minutes_sha(jsonb_build_object('s', r.sections, 'f', r.figures, 'y', r.year, 'q', r.quarter));
  update public.audit_reports set status = 'issued', issued_at = now(), issued_by_name = public.signer_name(r.company_id), text_hash = h where id = p_id;
  return h;
end $$;

-- ================= 11. legal affairs: contract approval by the authority matrix, old contracts, response time, budget, reminders =================
alter table public.agreements drop constraint if exists agreements_lifecycle_check;
alter table public.agreements add constraint agreements_lifecycle_check check (lifecycle is null or lifecycle in ('draft','legal_review','authority','approved','signed'));
alter table public.agreements add column if not exists archived boolean not null default false;
alter table public.appr_rules drop constraint if exists appr_rules_doc_type_check;
alter table public.appr_rules add constraint appr_rules_doc_type_check check (doc_type in ('sales_invoice','sales_order','quote','credit_note','payment_out','journal','purchase_order','purchase_bill','agreement'));
alter table public.doa_rules drop constraint if exists doa_rules_doc_type_check;
alter table public.doa_rules add constraint doa_rules_doc_type_check check (doc_type is null or doc_type in ('sales_invoice','sales_order','quote','credit_note','payment_out','journal','purchase_order','purchase_bill','agreement'));
alter table public.appr_rules add column if not exists agreement_kind text check (agreement_kind in ('service','maintenance','lease','supply','subscription','consulting','other'));
alter table public.doa_rules add column if not exists agreement_kind text check (agreement_kind in ('service','maintenance','lease','supply','subscription','consulting','other'));
select public.b7_patch('public.appr_type_ar(text)', array['when ''purchase_bill'' then ''فاتورة مشتريات''', 'when ''purchase_bill'' then ''فاتورة مشتريات'' when ''agreement'' then ''عقد''']);
select public.b7_patch('public.doa_apply(uuid)', array[
  'min_amount = coalesce(d.limit_from, 0) and branch_id is null;', 'min_amount = coalesce(d.limit_from, 0) and branch_id is null and agreement_kind is not distinct from d.agreement_kind;',
  'insert into public.appr_rules(company_id, doc_type, min_amount, steps, note) values (p_company, d.doc_type, coalesce(d.limit_from, 0), st, ''من جدول الصلاحيات: '' || d.action)',
  'insert into public.appr_rules(company_id, doc_type, min_amount, steps, note, agreement_kind) values (p_company, d.doc_type, coalesce(d.limit_from, 0), st, ''من جدول الصلاحيات: '' || d.action, d.agreement_kind)']);
-- after the legal team agrees, the contract goes to whoever the authority matrix names for its value and kind; without a rule for contracts it
-- is approved as before
create or replace function public.agreement_legal_decide(p_agreement uuid, p_ok boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.agreements; r public.appr_rules; mk uuid;
begin
  select * into a from public.agreements where id = p_agreement for update;
  if not found or a.company_id not in (select public.legal_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if a.lifecycle <> 'legal_review' then raise exception 'العقد ليس قيد المراجعة القانونية'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب الملاحظات المطلوب تعديلها'; end if;
  if p_ok then
    select x.* into r from public.appr_rules x where x.company_id = a.company_id and x.doc_type = 'agreement' and x.active and a.value > x.min_amount and (x.agreement_kind is null or x.agreement_kind = a.kind) and x.branch_id is null
     order by (x.agreement_kind is not null) desc, x.min_amount desc limit 1;
  end if;
  update public.agreements set lifecycle = case when not p_ok then 'draft' when r.id is not null then 'authority' else 'approved' end, legal_note = nullif(btrim(coalesce(p_note, '')), '') where id = a.id;
  if r.id is not null then
    select requester into mk from public.legal_requests where id = a.legal_request_id;
    mk := coalesce(mk, a.created_by, (select auth.uid()));
    insert into public.appr_requests(company_id, no, doc_type, amount, title, rpc, args, maker, maker_name, steps, escalate_hours, doc_id)
    values (a.company_id, public.next_doc_no(a.company_id, 'AP'), 'agreement', a.value, left(a.no || ' · ' || a.title, 300), 'agreement', jsonb_build_object('p_agreement', a.id), mk,
            coalesce((select name from public.member_names(a.company_id) where user_id = mk), public.signer_name(a.company_id)), public.appr_expand(a.company_id, mk, r.steps), r.escalate_hours, a.id);
  end if;
  if a.legal_request_id is not null then
    update public.legal_requests set status = 'answered', answered_at = coalesce(answered_at, now()), assignee_name = coalesce(assignee_name, public.signer_name(a.company_id)),
           answer = coalesce(nullif(btrim(coalesce(p_note, '')), ''), case when p_ok then 'معتمد قانونيا' else answer end) where id = a.legal_request_id;
  end if;
end $$;
create or replace function public.agreement_appr_done() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.doc_type <> 'agreement' or new.status = old.status then return new; end if;
  if new.status = 'approved' then
    update public.agreements set lifecycle = 'approved' where id = new.doc_id and company_id = new.company_id and lifecycle = 'authority' and value = new.amount;
    if not found then raise exception 'تغيّر العقد عن المعتمد، أرسله من جديد'; end if;
    new.status := 'done'; new.done_at := now();   -- nothing else is issued: the contract is now ready to sign
  elsif new.status in ('rejected','cancelled') then
    update public.agreements set lifecycle = 'draft', legal_note = left(concat_ws(' · ', 'أعيد من صاحب الصلاحية', (select x.note from public.appr_actions x where x.request_id = new.id and not x.ok order by x.at desc limit 1)), 2000) where id = new.doc_id and company_id = new.company_id and lifecycle = 'authority';
  end if;
  return new;
end $$;
create trigger agreement_appr_done before update of status on public.appr_requests for each row execute function public.agreement_appr_done();
select public.b7_patch('public.agreements_cycle_lock()', array[
  'if terms and old.lifecycle = ''legal_review'' then', 'new.archived := old.archived;
    if terms and old.lifecycle = ''authority'' then raise exception ''العقد عند صاحب الصلاحية؛ انتظر قراره ثم عدّله''; end if;
    if terms and old.lifecycle = ''legal_review'' then',
  'new.signed_on := null; new.our_signatory := null;', 'new.archived := false; new.signed_on := null; new.our_signatory := null;']);

-- the archive of contracts signed on paper before Waad: the scanned file keeps its text (read on the user's own device), so the search finds words inside it
alter table public.agreement_files add column if not exists text_body text check (length(text_body) <= 400000);
create policy agreement_files_legal on public.agreement_files for select using (agreement_id in (select a.id from public.agreements a where a.lifecycle is not null and a.company_id in (select public.legal_read_cos())));
create policy agreement_files_legal_add on public.agreement_files for insert with check (company_id in (select public.legal_cos()) and agreement_id in (select a.id from public.agreements a where a.archived and a.company_id = agreement_files.company_id));
do $$ declare c text; begin
  foreach c in array array['agreement_clauses_legal','agreement_comments_read','agreement_versions_read','agreements_legal'] loop
    execute (select format('alter policy %I on public.%I using (%s)', policyname, tablename, replace(replace(qual, 'legal_cos() AS legal_cos', 'legal_read_cos() AS legal_read_cos'), 'SELECT legal_read_cos()', 'SELECT public.legal_read_cos()')) from pg_policies where schemaname = 'public' and policyname = c);
  end loop;
end $$;
create or replace function public.agreement_archive_add(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare dir text := coalesce(p->>'direction', 'purchase'); v uuid; pt uuid := nullif(p->>'party', '')::uuid; en date := nullif(p->>'end', '')::date;
begin
  if dir not in ('sale','purchase') then raise exception 'اختر الاتجاه'; end if;
  if not (public.fin_can(p_company, case when dir = 'sale' then 'sales' else 'purch' end) or p_company in (select public.legal_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pt is null or not exists(select 1 from public.parties where id = pt and company_id = p_company) then raise exception 'اختر الطرف'; end if;
  if nullif(p->>'signed', '') is null or (p->>'signed')::date > public.riyadh_today() then raise exception 'اكتب تاريخ توقيع العقد'; end if;
  insert into public.agreements(company_id, direction, party_id, kind, title, start_date, end_date, value, billing, status, notes, lifecycle, signed_on, archived, our_signatory, their_signatory)
  values (p_company, dir, pt, coalesce(nullif(p->>'kind', ''), 'other'), btrim(p->>'title'), coalesce(nullif(p->>'start', '')::date, (p->>'signed')::date), en, coalesce(nullif(p->>'value', '')::numeric, 0), 'none', case when en < public.riyadh_today() then 'ended' else 'active' end,
    nullif(btrim(coalesce(p->>'notes', '')), ''), 'signed', (p->>'signed')::date, true, nullif(btrim(coalesce(p->>'ours', '')), ''), nullif(btrim(coalesce(p->>'theirs', '')), '')) returning id into v;
  return v;
end $$;
create or replace function public.agreement_file_text(p_file uuid, p_text text) returns void
language plpgsql security definer set search_path = public as $$
declare f public.agreement_files; a public.agreements;
begin
  select * into f from public.agreement_files where id = p_file; select * into a from public.agreements where id = f.agreement_id;
  if a.id is null or not (public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end) or a.company_id in (select public.legal_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.agreement_files set text_body = left(nullif(btrim(regexp_replace(coalesce(p_text, ''), '\s+', ' ', 'g')), ''), 400000) where id = p_file;
end $$;
-- text as it is compared in a search: letters folded, no spaces or marks, no definite article anywhere (the device's reading of a scan often joins two
-- words). Unlike legal_norm (party names) it keeps every word
create or replace function public.contract_norm(p text) returns text language sql immutable set search_path = public as $$
  select replace(regexp_replace(translate(lower(coalesce(p, '')), U&'\0623\0625\0622\0671\0649\0629\0624\0626\0640', U&'\0627\0627\0627\0627\064A\0647\0648\064A'), '[^a-z0-9\u0621-\u064A\u0660-\u0669]', '', 'g'), U&'\0627\0644', '')
$$;
-- runs with the caller's own rights: a contract he cannot open never appears
create or replace function public.contract_search(p_company uuid, p_q text) returns table(id uuid, no text, title text, party text, lifecycle text, archived boolean, signed_on date, file_name text, hit text)
language sql stable security invoker set search_path = public as $$
  with q as (select public.contract_norm(p_q) c where length(public.contract_norm(p_q)) >= 2)
  select a.id, a.no, a.title, p.name, a.lifecycle, a.archived, a.signed_on, f.file_name,
         case when f.id is not null then substr(f.text_body, greatest((position(q.c in f.c) * length(f.text_body)::numeric / greatest(length(f.c), 1))::int - 50, 1), 180) end
    from q join public.agreements a on a.company_id = p_company left join public.parties p on p.id = a.party_id
    left join lateral (select x.id, x.file_name, x.text_body, z.c from public.agreement_files x cross join lateral (select public.contract_norm(x.text_body) c) z where x.agreement_id = a.id and x.text_body is not null and position(q.c in z.c) > 0 limit 1) f on true
   where f.id is not null or position(q.c in public.contract_norm(coalesce(a.title, '') || ' ' || coalesce(a.no, '') || ' ' || coalesce(p.name, '') || ' ' || coalesce(a.notes, ''))) > 0
   order by a.signed_on desc nulls last, a.no desc limit 100
$$;
revoke all on function public.contract_norm(text) from public, anon;
grant execute on function public.contract_norm(text) to authenticated;
revoke all on function public.legal_norm(text) from public, anon;
grant execute on function public.legal_norm(text) to authenticated;

alter table public.legal_requests add column if not exists first_reply_at timestamptz;
update public.legal_requests set first_reply_at = answered_at where first_reply_at is null and answered_at is not null;
create or replace function public.legal_first_reply() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.first_reply_at is null and old.status = 'open' and new.status in ('in_progress','answered') then new.first_reply_at := now(); end if; return new;
end $$;
create trigger legal_first_reply before update on public.legal_requests for each row execute function public.legal_first_reply();
create table public.legal_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  hearing_days int[] not null default '{7,1,0}' check (cardinality(hearing_days) between 1 and 6 and hearing_days <@ '{0,1,2,3,4,5,6,7,10,14,21,30}'), reply_days int not null default 3 check (reply_days between 1 and 60)
);
create table public.legal_budgets (
  company_id uuid not null references public.companies(id) on delete cascade, year int not null check (year between 2000 and 2100), amount numeric(16,2) not null check (amount >= 0), note text check (length(note) <= 500), primary key (company_id, year)
);
create or replace function public.legal_settings_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_company not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  insert into public.legal_settings(company_id) values (p_company) on conflict do nothing;
  update public.legal_settings set hearing_days = coalesce((select array_agg(distinct x::int order by x::int desc) from jsonb_array_elements_text(p->'hearing_days') x), hearing_days), reply_days = coalesce((p->>'reply_days')::int, reply_days) where company_id = p_company;
  if p ? 'budget_year' then
    insert into public.legal_budgets(company_id, year, amount, note) values (p_company, (p->>'budget_year')::int, coalesce(nullif(p->>'budget', '')::numeric, 0), nullif(btrim(coalesce(p->>'budget_note', '')), '')) on conflict (company_id, year) do update set amount = excluded.amount, note = excluded.note;
  end if;
end $$;
create or replace function public.legal_kpis(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := make_date(p_year, 1, 1); t date := make_date(p_year, 12, 31); rd int; sp numeric; bg numeric;
begin
  if p_company not in (select public.legal_dept_read_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  rd := coalesce((select reply_days from public.legal_settings where company_id = p_company), 3);
  select coalesce(sum(a), 0) into sp from (select amount a from public.legal_case_fees_vis where company_id = p_company and date between f and t union all select amount from public.legal_time_vis where company_id = p_company and amount is not null and worked_on between f and t) x;
  select amount into bg from public.legal_budgets where company_id = p_company and year = p_year;
  return jsonb_build_object('year', p_year, 'reply_target', rd,
    'requests', (select count(*) from public.legal_requests where company_id = p_company and created_at::date between f and t),
    'first_reply_days', (select round(avg(extract(epoch from first_reply_at - created_at) / 86400)::numeric, 1) from public.legal_requests where company_id = p_company and created_at::date between f and t and first_reply_at is not null),
    'answer_days', (select round(avg(extract(epoch from answered_at - created_at) / 86400)::numeric, 1) from public.legal_requests where company_id = p_company and created_at::date between f and t and answered_at is not null),
    'on_time_pct', (select round(100.0 * count(*) filter (where first_reply_at <= created_at + make_interval(days => rd)) / nullif(count(*), 0), 1) from public.legal_requests where company_id = p_company and created_at::date between f and t and (first_reply_at is not null or created_at < now() - make_interval(days => rd))),
    'by_kind', coalesce((select jsonb_agg(jsonb_build_object('kind', kind, 'n', n, 'days', d) order by n desc) from (select kind, count(*) n, round(avg(extract(epoch from first_reply_at - created_at) / 86400)::numeric, 1) d from public.legal_requests where company_id = p_company and created_at::date between f and t group by kind) x), '[]'),
    'results', coalesce((select jsonb_object_agg(result, n) from (select result, count(*) n from public.legal_cases_vis where company_id = p_company and result is not null and closed_on between f and t group by 1) x), '{}'),
    'closed', (select count(*) from public.legal_cases_vis where company_id = p_company and closed_on between f and t), 'won_pct', (select round(100.0 * count(*) filter (where result in ('won','partial','settled')) / nullif(count(*), 0), 1) from public.legal_cases_vis where company_id = p_company and result is not null and closed_on between f and t),
    'claimed', (select coalesce(sum(claim_amount), 0) from public.legal_cases_vis where company_id = p_company and our_role = 'defendant' and closed_on between f and t), 'judged', (select coalesce(sum(judgment_amount), 0) from public.legal_cases_vis where company_id = p_company and our_role = 'defendant' and closed_on between f and t),
    'spend', sp, 'budget', bg, 'left', bg - sp, 'months', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'a', a) order by m) from (select to_char(d, 'YYYY-MM') m, sum(a) a from (select date d, amount a from public.legal_case_fees_vis where company_id = p_company and date between f and t union all select worked_on, amount from public.legal_time_vis where company_id = p_company and amount is not null and worked_on between f and t) z group by 1) x), '[]'));
end $$;

-- dates for the calendar: the hearings of the person's cases, his board meetings
create or replace function public.gov_legal_dates(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := (select auth.uid()); lg boolean := p_company in (select public.legal_dept_read_cos()); gv boolean := p_company in (select public.gov_read_cos());
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 100 then raise exception 'الفترة طويلة'; end if;
  return coalesce((select jsonb_agg(x order by x->>'at') from (
    select jsonb_build_object('k', 'hear', 'at', h.at, 'd', (h.at at time zone 'Asia/Riyadh')::date, 'title', c.no || ' · ' || c.title, 'place', h.place) x from public.legal_hearings h join public.legal_cases c on c.id = h.case_id
     where h.company_id = p_company and (h.at at time zone 'Asia/Riyadh')::date between p_from and p_to and (lg or c.lawyer_user = me) and public.tier_ok(p_company, 'riyada') and c.id not in (select public.legal_hidden_ids())
    union all
    select jsonb_build_object('k', 'board', 'at', m.at, 'd', (m.at at time zone 'Asia/Riyadh')::date, 'title', b.name, 'place', m.place) from public.gov_meetings m join public.gov_bodies b on b.id = m.body_id
     where m.company_id = p_company and m.status <> 'cancelled' and (m.at at time zone 'Asia/Riyadh')::date between p_from and p_to and (gv or m.body_id in (select public.my_gov_bodies()))) z), '[]');
end $$;
-- the bell: what waits for me here
create or replace function public.gov7_bell(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := (select auth.uid()); td date := public.riyadh_today(); emp uuid;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  emp := public.my_employee(p_company);
  return jsonb_build_object(
    'hearings', coalesce((select jsonb_agg(jsonb_build_object('no', c.no, 'at', h.at, 'place', h.place) order by h.at) from public.legal_hearings h join public.legal_cases c on c.id = h.case_id
        where h.company_id = p_company and h.at > now() and h.at < now() + interval '8 days' and public.tier_ok(p_company, 'riyada') and (c.lawyer_user = me or (c.lawyer_user is null and p_company in (select public.legal_dept_cos()))) and c.id not in (select public.legal_hidden_ids())), '[]'),
    'invites', (select count(*) from public.gov_invites i join public.gov_members g on g.id = i.member_id join public.gov_meetings m on m.id = i.meeting_id where i.company_id = p_company and g.user_id = me and i.rsvp is null and m.status = 'planned' and m.at > now()),
    'risk_actions', (select count(*) from public.risk_actions where company_id = p_company and owner_user = me and status in ('open','in_progress')), 'risk_late', (select count(*) from public.risk_actions where company_id = p_company and owner_user = me and status in ('open','in_progress') and due < td),
    'capa', (select count(*) from public.capa where company_id = p_company and owner_emp = emp and status in ('open','action')), 'capa_late', (select count(*) from public.capa where company_id = p_company and owner_emp = emp and status in ('open','action') and due < td),
    'reports', (select count(*) from public.audit_engagements where company_id = p_company and me = any(distribution) and status = 'reported' and report_on > td - 14),
    'calib', case when p_company in (select public.quality_cos()) then (select count(*) from public.calib_devices where company_id = p_company and status <> 'retired' and next_due <= td + 14) else 0 end,
    'vendor_q', case when p_company in (select public.grc_cos('risk')) then (select count(*) from public.vendor_q where company_id = p_company and status = 'submitted') else 0 end,
    'doc_copies', case when p_company in (select public.pol_cos()) then (select count(*) from public.policy_copies c join public.policies p on p.id = c.policy_id where c.company_id = p_company and c.returned_on is null and (c.version < p.version or not p.active)) else 0 end,
    'no_handler', public.has_role(p_company, array['owner']) and exists(select 1 from public.grc_settings where company_id = p_company and wb_enabled) and not exists(select 1 from public.grc_team t join public.members m on m.company_id = t.company_id and m.user_id = t.user_id where t.company_id = p_company and t.area = 'cases'));
end $$;
-- phone alerts (Waad's own push; the notify job): a hearing to the lawyer named on the case (else the legal team), invitations and votes, minutes to
-- sign, my actions. A confidential case never shows its title or place on a phone.
create or replace function public.gov7_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language sql stable security definer set search_path = public as $$
  with dev as (select distinct s.user_id u from public.push_subscriptions s), td as (select public.riyadh_today() d),
  hear as (select h.id, h.at, h.place, c.no, c.title, c.confidential, c.company_id c, c.id cid, c.lawyer_user, (h.at at time zone 'Asia/Riyadh')::date - td.d left_d
             from td, public.legal_hearings h join public.legal_cases c on c.id = h.case_id left join public.legal_settings s on s.company_id = h.company_id
            where h.at > now() and h.at < now() + interval '31 days' and h.result is null and (h.at at time zone 'Asia/Riyadh')::date - td.d = any(coalesce(s.hearing_days, '{7,1,0}')) and public.tier_ok(h.company_id, 'riyada')),
  ev as (
    select dev.u, 'hear:' || h.id || ':' || extract(epoch from h.at)::bigint || ':' || h.left_d k, case h.left_d when 0 then 'جلسة قضية اليوم' when 1 then 'جلسة قضية غدا' else 'جلسة قضية بعد ' || h.left_d || ' أيام' end t,
           h.no || ' — ' || to_char(h.at at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI') || case when h.confidential then '' else coalesce(' — ' || h.title, '') || coalesce(' — ' || h.place, '') end b, '#/legal?t=cases' l
      from hear h join public.members m on m.company_id = h.c join dev on dev.u = m.user_id
     where public.member_live(m.employee_id, m.role) and (not h.confidential or exists(select 1 from public.legal_access a where a.ref_id = h.cid and a.user_id = m.user_id))
       and case when h.lawyer_user is not null then m.user_id = h.lawyer_user when exists(select 1 from public.legal_team t where t.company_id = h.c) then exists(select 1 from public.legal_team t where t.company_id = h.c and t.user_id = m.user_id) else m.role in ('owner','admin') end
    union all
    select g.user_id, 'ginv:' || i.id, case i.kind when 'vote' then 'قرار بانتظار تصويتك' else 'دعوة إلى اجتماع' end, b.name || case when i.kind = 'meeting' then ' — ' || to_char(m.at at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI') else '' end, '#/board'
      from public.gov_invites i join public.gov_members g on g.id = i.member_id join dev on dev.u = g.user_id join public.gov_bodies b on b.id = g.body_id left join public.gov_meetings m on m.id = i.meeting_id where i.sent_at > now() - interval '2 days' and i.seen_at is null
    union all
    select g.user_id, 'gmin:' || m.id || ':' || m.minutes_version || ':' || m.minutes_round, 'محضر بانتظار اعتمادك وتوقيعك', b.name, '#/board'
      from public.gov_meetings m join public.gov_bodies b on b.id = m.body_id join public.gov_members g on g.body_id = b.id join dev on dev.u = g.user_id
     where m.minutes_status = 'circulated' and (g.until is null or g.until >= public.riyadh_today()) and g.role <> 'observer' and not exists(select 1 from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.round = m.minutes_round and a.action = 'sign')
    union all
    select a.owner_user, 'ract:' || a.id || ':' || a.due, 'إجراء مطلوب منك', left(a.title, 100) || ' — ' || a.due, '#/mygrc' from td, public.risk_actions a join dev on dev.u = a.owner_user where a.status in ('open','in_progress') and a.due between td.d - 7 and td.d + 3)
  select ev.u, ev.k, ev.t, ev.b, ev.l from ev where not exists(select 1 from public.push_sent p where p.user_id = ev.u and p.key = ev.k)
$$;

-- ================= 12. attachments of evidence and calibration certificates move to the private store =================
create or replace function public.file_tables() returns text[] language sql immutable as $$
  select array['agreement_files','archive_docs','candidate_files','company_document_files','contract_files','custody_files','document_files',
               'project_docs','purchase_bill_files','request_attachments','supplier_inbox_files','travel_files','vehicle_files','mail_applications','gov_docs','law_firm_files',
               'supplier_files','it_files','legal_files','platform_contract_files','audit_evidence','calib_records']
$$;
select public.b7_patch('public.file_max_bytes(text)', array['when ''legal_files'' then 15728640', 'when ''legal_files'' then 15728640 when ''audit_evidence'' then 15728640']);
select public.b7_patch('public.company_files_bytes(uuid)', array['union all select company_id, length(data)::bigint * 3 / 4 from public.audit_evidence where data is not null', 'union all select company_id, size from public.audit_evidence
    union all select company_id, size from public.calib_records
    union all select company_id, length(data)::bigint * 3 / 4 from public.wb_files']);
select public.b7_patch('public.finding_evidence_add(uuid, text, text, text, text)', array['if length(p_data) > 7000000 then raise exception ''الملف أكبر من 5 ميجابايت''; end if;', 'if length(p_data) > 21000000 then raise exception ''الملف أكبر من 15 ميجابايت''; end if;']);
select public.b7_patch('public.doc_request_reply(uuid, text, text, text, text)', array['if length(p_data) > 7000000 then raise exception ''الملف أكبر من 5 ميجابايت''; end if;', 'if length(p_data) > 21000000 then raise exception ''الملف أكبر من 15 ميجابايت''; end if;']);
do $$ declare t text; begin
  foreach t in array array['audit_evidence','calib_records'] loop
    execute format('drop trigger if exists files_quota on public.%I', t);
    execute format('create unique index %I on public.%I(path) where path is not null', t || '_path', t);
    execute format('create index %I on public.%I(id) where data is not null', t || '_to_move', t);
    execute format('create trigger aa_file_size before insert or update of data, size, path on public.%I for each row execute function public.file_size_guard()', t);
    execute format('create trigger files_quota before insert or update of data on public.%I for each row execute function public.files_quota_guard()', t);
    execute format('create trigger zz_file_path_guard before insert or update of path on public.%I for each row execute function public.file_path_guard()', t);
    execute format('create trigger file_trash after delete on public.%I for each row when (old.path is not null) execute function public.file_trash_add()', t);
  end loop;
end $$;

-- ================= 13. rules, change log, the read-only guard, grants =================
do $$
declare t text; w text; r text; f regprocedure;
begin
  -- table, who writes, who reads ('' = written by functions only)
  for t, w, r in values
    ('gov_agenda_items','public.gov_cos()','public.gov_read_cos()'), ('gov_attendance','public.gov_cos()','public.gov_read_cos()'), ('gov_share_att','public.gov_cos()','public.gov_read_cos()'), ('gov_member_files','public.gov_cos()','public.gov_read_cos()'),
    ('gov_minutes_versions','','public.gov_read_cos()'), ('gov_invites','','public.gov_read_cos()'), ('gov_share_votes','','public.gov_read_cos()'), ('gov_disc_links','','' ), ('gov_doc_notes','',''),
    ('share_holders','public.share_cos()','public.share_read_cos()'), ('share_moves','public.share_cos()','public.share_read_cos()'),
    ('risk_actions','public.grc_cos(''risk'')','public.grc_cos(''read'')'), ('kpi_lib','public.role_cos(array[''owner'',''admin''])','public.role_cos(array[''owner'',''admin''])'), ('kpi_values','','public.role_cos(array[''owner'',''admin''])'),
    ('vendor_q','','public.grc_cos(''read'')'), ('policy_copies','','public.pol_cos()'), ('audit_checklists','public.grc_cos(''audit'')','public.grc_cos(''read'')'),
    ('calib_devices','public.quality_cos()','public.quality_cos()'), ('calib_records','public.quality_cos()','public.quality_cos()'), ('capa','public.quality_cos()','public.quality_cos()'), ('quality_costs','public.quality_cos()','public.quality_cos()'),
    ('wb_files','',''), ('wb_exclusions','',''), ('audit_report_versions','','public.grc_cos(''read'')'), ('audit_time','public.grc_cos(''audit'')','public.grc_cos(''read'')'), ('audit_capacity','public.grc_cos(''audit'')','public.grc_cos(''read'')'),
    ('audit_sample_draws','','public.grc_cos(''read'')'), ('audit_reports','','public.grc_cos(''read'')'), ('legal_settings','','public.legal_dept_read_cos()'), ('legal_budgets','','public.legal_dept_read_cos()') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if w <> '' then
      execute format('create policy %I on public.%I for all using (company_id in (select %s)) with check (company_id in (select %s))', t || '_w', t, w, w);
      execute format('grant select, insert, update, delete on public.%I to authenticated', t); end if;
    if r <> '' then
      execute format('create policy %I on public.%I for select using (company_id in (select %s))', t || '_r', t, r);
      execute format('grant select on public.%I to authenticated', t); end if;
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    if t not like 'wb\_%' and t not in ('gov_disc_links','kpi_values','gov_doc_notes','legal_settings') then execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
  foreach t in array array['legal_access'] loop execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t); end loop;
end $$;
revoke update, delete on public.share_moves from authenticated;
revoke delete on public.capa, public.calib_records, public.calib_devices, public.share_holders, public.risk_actions, public.kpi_lib from authenticated;
-- the people of a body read its agenda, attendance, approved minutes, and their own invitations, comments and file; nothing of another body
create policy gov_agenda_items_member on public.gov_agenda_items for select using (meeting_id in (select g.id from public.gov_meetings g where g.body_id in (select public.my_gov_bodies())));
create policy gov_attendance_member on public.gov_attendance for select using (meeting_id in (select g.id from public.gov_meetings g where g.body_id in (select public.my_gov_bodies())));
create policy gov_minutes_versions_member on public.gov_minutes_versions for select using (meeting_id in (select g.id from public.gov_meetings g where g.body_id in (select public.my_gov_bodies())));
create policy gov_invites_mine on public.gov_invites for select using (member_id in (select m.id from public.gov_members m where m.user_id = (select auth.uid())));
create policy gov_doc_notes_mine on public.gov_doc_notes for select using (member_id in (select m.id from public.gov_members m where m.user_id = (select auth.uid()))
  or (shared and doc_id in (select d.id from public.gov_docs d join public.gov_meetings g on g.id = d.meeting_id where g.body_id in (select public.my_gov_bodies()))) or (shared and company_id in (select public.gov_read_cos())));
grant select on public.gov_doc_notes to authenticated;
create policy gov_member_files_mine on public.gov_member_files for select using (member_id in (select m.id from public.gov_members m where m.user_id = (select auth.uid())));
create policy audit_reports_body_r on public.audit_reports for select using (status = 'issued' and (company_id in (select public.gov_read_cos()) or body_id in (select public.my_gov_bodies())));
create policy capa_mine on public.capa for select using (owner_emp in (select public.my_emp_ids()));
create policy kpi_lib_mine on public.kpi_lib for select using (owner_user = (select auth.uid()) and company_id in (select public.my_cos()));
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('gov_vote_result','gov_minutes_circulate','gov_minutes_act','gov_minutes_finalize','gov_minutes_correct','gov_minutes_state','gov_minutes_version','gov_invite_send','gov_rsvp','gov_doc_note',
      'gov_member_record','gov_exec_set','gov_disc_register','gov_disc_link','gov_disc_revoke','share_register','share_seed','gov_share_quorum','gov_share_vote','my_risk_actions','risk_action_report','kpi_put','kpi_refresh','vendor_q_send','vendor_q_decide','obligations_import',
      'policy_doc_set','policy_withdraw','policy_copy_issue','policy_copy_return','audit_checklist_apply','quality_dashboard','capa_from_ticket','capa_of_ticket','wb_file','wb_exclude','wb_exclude_decide','grc_gov_set','audit_report_issue','audit_reopen','my_audit_reports','audit_hours','audit_sample_size',
      'audit_sample_draw','audit_sample_check','findings_register','audit_plan_approve','audit_report_figures','audit_committee_save','audit_committee_issue','agreement_archive_add','agreement_file_text','contract_search','legal_settings_set','legal_kpis','gov_legal_dates','gov7_bell','gov_meeting_kept','gov_unlocked') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('gov_portal_minutes','gov_portal_vote','gov_portal_rsvp','gov_portal_note','gov_disc_public','vendor_q_view','vendor_q_submit','wb_attach') loop
    execute format('revoke all on function %s from public', f); execute format('grant execute on function %s to anon, authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('gov_minutes_do','gov_minutes_content','gov_minutes_sha','gov_minutes_signers','gov_minutes_missing','gov_minutes_guard','gov_part_guard','gov_frozen','gov_res_lock','gov_member_keep','gov_invite_put','gov_rsvp_do','gov_note_put',
      'gov_member_file_guard','gov_disc_rows','share_balance','share_guard','share_holder_no','gov_share_att_guard','risk_ref','risk_action_guard','kpi_lib_guard','calib_guard','capa_guard','audit_engagement_guard','audit_keep','audit_time_sum','audit_pop','audit_pick','audit_plan_touch','agreement_appr_done','legal_first_reply',
      'legal_wall_trg','legal_no_delete','gov7_push_due','file_tables') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
drop function public.b7_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
