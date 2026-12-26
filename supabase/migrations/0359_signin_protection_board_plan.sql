-- 0359 (owner's decision 2026-12-26): (A) the account lock is on by default, and a stranger cannot use it to keep a manager out;
-- (D) the board opens from «ريادة»; the authority matrix, the strategic plan and board pay stay in «مؤسسات».
--
-- A. What was wrong with switching 0339 on for everyone: login_fail_note is called by the sign-in page before anyone is known, so
-- anybody who knows an e-mail could report ten false failures every half hour and the manager would never see his data again. Now:
--   1. a lock belongs to the ADDRESS the failures came from (IPv6: its /64 network): failures from elsewhere never touch a sign-in here;
--   2. only failures BEFORE the session began count: an open session is never interrupted, and later failures never lengthen its lock;
--   3. a sign-in that did not rest on the password alone is not locked: two-step verification (aal2), the link sent to the person's own
--      e-mail («نسيت كلمة المرور»), Google / Microsoft;
--   4. a lock closes ONE company's data: the company whose rule it is. The owner of A who also manages B, locked by B, keeps A.
-- What a colleague behind the same address can still do: lock new password sign-ins of a manager who signs in by staff number (no mailbox)
-- and has no two-step verification, until the owner or an admin unlocks him. After an unlock no failure counts for 24 hours, so the
-- colleague cannot do it again that day; two-step verification ends it for good (the settings page says so).
-- Recorded failures are capped per person and network, and per person over all networks (the check reads them on every request): somebody
-- reporting from five networks can fill the second cap, and later failures of that hour are not recorded.
-- What it does not do: a program that talks to the sign-in service directly never reports its failures here. Those are stopped by the
-- service's own rate limits and the robot check (docs/ops/login-protection.md); the hook that could count them in the database
-- (password verification hook) is not in Supabase's free plan.

/* ================= A. the lock ================= */
-- on for every company, once: running this file again never switches it back on for a company that switched it off
do $$ begin
  if not exists(select 1 from pg_attrdef d join pg_attribute a on a.attrelid = d.adrelid and a.attnum = d.adnum
                 where d.adrelid = 'public.companies'::regclass and a.attname = 'lock_after') then
    update public.companies set lock_after = 10, lock_minutes = 30 where lock_after is null;
    alter table public.companies alter column lock_after set default 10;
    alter table public.companies alter column lock_minutes set default 30;
  end if;
end $$;

-- pure (tested): the network an address belongs to; one home or phone on IPv6 changes its address inside a /64 all day
create or replace function public.ip_net(p_ip text) returns text
language plpgsql immutable set search_path = public as $$
begin
  if p_ip is null then return null; end if;
  return case when family(p_ip::inet) = 6 then text(network(set_masklen(p_ip::inet, 64))) else host(p_ip::inet) end;
exception when others then return p_ip;
end $$;
revoke all on function public.ip_net(text) from public, anon, authenticated;

-- a failed sign-in, told by the sign-in page; nothing is answered. Per hour: 20 for one person from one network (the highest lock limit),
-- 100 for one person, 120 from one network (an office shares one address)
create or replace function public.login_fail_note(p_email text) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid; v_ip text := public.req_ip(); v_net text := public.ip_net(public.req_ip());
begin
  if p_email is null or length(p_email) > 200 then return; end if;
  if v_ip is not null and (select count(*) from public.login_events where ip = v_ip and not ok and at > now() - interval '1 hour') >= 120 then return; end if;
  select u.id into uid from auth.users u where lower(u.email) = lower(btrim(p_email));
  if uid is null or not exists(select 1 from public.members m where m.user_id = uid) then return; end if;
  if (select count(*) >= 100 or count(*) filter (where public.ip_net(ip) is not distinct from v_net) >= 20
        from public.login_events where user_id = uid and not ok and at > now() - interval '1 hour') then return; end if;
  insert into public.login_events(user_id, ok, method, ip, ua) values (uid, false, case when lower(p_email) like '%@staff.waad.app' then 'staff' else 'password' end, v_ip, public.req_ua());
end $$;
revoke all on function public.login_fail_note(text) from public;
grant execute on function public.login_fail_note(text) to anon, authenticated;

-- until when a sign-in made at p_before from network p_net is locked by this company's rule (null = not locked): the last failure from
-- that network before the sign-in, if the failures of the lock_minutes before it reach the limit. After an unlock none counts for 24 hours
create or replace function public.lock_from(p_user uuid, p_company uuid, p_net text, p_before timestamptz) returns timestamptz
language sql stable security definer set search_path = public as $$
  select case when public.lock_hit((select count(*)::int from public.login_events l
                where l.user_id = p_user and not l.ok and public.ip_net(l.ip) is not distinct from p_net and l.at <= x.last_at
                  and l.at > greatest(x.last_at - make_interval(mins => c.lock_minutes), x.since)), c.lock_after)
              then x.last_at + make_interval(mins => c.lock_minutes) end
    from public.companies c
    cross join lateral (select max(l.at) as last_at, un.since
        from (select coalesce(max(u.at) + interval '24 hours', '-infinity') as since from public.acct_unlocks u where u.user_id = p_user and u.company_id = c.id) un
        join public.login_events l on l.user_id = p_user and not l.ok and public.ip_net(l.ip) is not distinct from p_net and l.at <= p_before
             and l.at > greatest(now() - make_interval(mins => c.lock_minutes), un.since)
       group by un.since) x
   where c.id = p_company and c.lock_after is not null
$$;
revoke all on function public.lock_from(uuid, uuid, text, timestamptz) from public, anon, authenticated;

-- my own locks, one row for each company that locks me (never one I own, never as a plain employee)
create or replace function public.lock_mine() returns table(company_id uuid, until timestamptz)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare u uuid := auth.uid(); j jsonb := auth.jwt(); amr jsonb := auth.jwt()->'amr'; sid text := auth.jwt()->>'session_id'; started timestamptz; net text;
begin
  if u is null then return; end if;
  -- the usual case ends here: no failure in the last day (the longest lock)
  if not exists(select 1 from public.login_events l where l.user_id = u and not l.ok and l.at > now() - interval '1 day') then return; end if;
  if coalesce(j->>'aal', '') = 'aal2' then return; end if;
  if jsonb_typeof(amr) = 'array' and jsonb_array_length(amr) > 0
     and not exists(select 1 from jsonb_array_elements(amr) e where coalesce(e->>'method', e #>> '{}') = 'password') then return; end if;
  if sid ~ '^[0-9a-f-]{36}$' then select s.created_at into started from auth.sessions s where s.id = sid::uuid and s.user_id = u; end if;
  net := public.ip_net(public.req_ip());
  return query select x.company_id, x.until from (
    select m.company_id, public.lock_from(u, m.company_id, net, coalesce(started, now())) as until
      from public.members m join public.companies c on c.id = m.company_id
     where m.user_id = u and c.lock_after is not null and m.role <> 'owner' and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0)) x
   where x.until > now();
end $$;
revoke all on function public.lock_mine() from public, anon, authenticated;

-- does this company lock me now? The list of my locks is worked out once per statement (as the check of 0339 was)
create or replace function public.lock_on(p_company uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); k text; c text;
begin
  if u is null or p_company is null then return false; end if;
  k := u::text || '|' || statement_timestamp()::text || '=';
  c := current_setting('waad.lockblk', true);
  if c is null or left(c, length(k)) <> k then
    c := k || coalesce((select string_agg(l.company_id::text, ',') from public.lock_mine() l), '');
    perform set_config('waad.lockblk', c, true);
  end if;
  return strpos(c, p_company::text) > length(k);
end $$;
revoke all on function public.lock_on(uuid) from public, anon, authenticated;

-- aal_ok() is about the person (second factor, e-mail domain, address); aal_ok_in(company) adds that company's own lock. Whatever opens a
-- company's data asks the second one
create or replace function public.aal_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select (coalesce(auth.jwt()->>'aal', 'aal1') = 'aal2'
      or (not exists(select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') and not public.mfa_required_me()))
     and not public.domain_block_me() and not public.ip_block_me()
$$;
create or replace function public.aal_ok_in(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$ select public.aal_ok() and not public.lock_on(p_company) $$;
revoke all on function public.aal_ok_in(uuid) from public, anon, authenticated;   -- asked only inside definer functions: alone it says nothing about membership

do $$
declare r record; m record; src text; n int := 0;
begin
  for m in select * from (values
      ('has_role','p_company'), ('is_member','p_company'), ('fin_can','p_company'), ('my_employee','p_company'), ('my_role','p_company'), ('adm_member','p_company'),
      ('api_key_create','p_company'), ('api_key_revoke','c'), ('audit_acc','company_id'), ('audit_cos','a.company_id'), ('my_audit_access','a.company_id'), ('auditor_read','company_id'),
      ('audit_indep_sign','p_company'), ('audit_qa_feedback','e.company_id'), ('audit_qa_mine','p_company'), ('auto_my','p_company'), ('budget_sub_mine','p_sub.company_id'),
      ('cs_agent','p_company'), ('cs_my_team_ids','tm.company_id'), ('csa_answer','i.company_id'), ('csa_mine','p_company'), ('gov_cos','m.company_id'),
      ('gov_eval_answer','(select v.company_id from public.gov_evaluations v where v.id = p_eval)'), ('gov_minutes_act','g.company_id'), ('gov_remun_approve','r.company_id'),
      ('gov_vote_cast','(select v.company_id from public.gov_resolutions v where v.id = p_res)'), ('legal_cos','m.company_id'), ('my_assisted_emps','m.company_id'),
      ('my_corr_ids','m.company_id'), ('my_mtg_ids','m.company_id'), ('my_tender_ids','rfq_committee.company_id'), ('my_tender_quote_ids','q.company_id'),
      ('po_step_mine','s.company_id'), ('pos_sup_pin_set','p_company'), ('proj_can','p_company'), ('prq_save','p_company'), ('quality_team_cos','t.company_id'),
      ('rebate_decide','s.company_id'), ('strat_approve','p.company_id'), ('tender_close_tech','r.company_id'), ('tender_score','r.company_id'),
      ('tender_sheet','(select v.company_id from public.rfqs v where v.id = p_rfq)'), ('wb_indep_cos','s.company_id'),
      ('zatca_onboard_info','p_company'), ('zatca_unit_off','p_company'), ('zatca_unit_onboard_info','p_company')) v(fn, co) loop
    n := 0;
    for r in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = m.fn loop
      src := pg_get_functiondef(r.oid); n := n + 1;
      if position('public.aal_ok()' in src) > 0 then execute replace(src, 'public.aal_ok()', 'public.aal_ok_in(' || m.co || ')');
      elsif position('aal_ok_in(' in src) = 0 then raise exception '0359: % does not check aal_ok', m.fn; end if;
    end loop;
    if n = 0 then raise exception '0359: % not found', m.fn; end if;
  end loop;
  -- a group's report holds every company of the group: a lock in any of them closes it for the group's reader
  src := pg_get_functiondef('public.group_reader_can(uuid)'::regprocedure);
  if position('lock_on(' in src) = 0 then
    if position('coalesce(public.aal_ok(), false)' in src) = 0 then raise exception '0359: group_reader_can'; end if;
    execute replace(src, 'coalesce(public.aal_ok(), false)', 'coalesce(public.aal_ok(), false) and not exists(select 1 from public.companies lc where lc.group_id = p_group and public.lock_on(lc.id))');
  end if;
end $$;
drop function if exists public.acct_lock_me();   -- 0339: one answer for all my companies

create or replace function public.lock_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('locked', count(*) > 0, 'until', max(until), 'minutes', ceil(extract(epoch from max(until) - now()) / 60)::int,
                            'companies', coalesce(jsonb_object_agg(company_id, ceil(extract(epoch from until - now()) / 60)::int), '{}')) from public.lock_mine()
$$;
-- who is locked now (from any network), for the owner / admins
create or replace function public.company_locks(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'name', x.name, 'until', x.until) order by x.until desc)
    from (select m.user_id, coalesce(e.full_name, u.email) as name,
                 (select max(public.lock_from(m.user_id, p_company, n.net, now())) from (select distinct public.ip_net(l.ip) as net from public.login_events l
                    where l.user_id = m.user_id and not l.ok and l.at > now() - interval '1 day') n) as until
            from public.members m join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id
           where m.company_id = p_company and m.role <> 'owner' and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0)) x
   where x.until > now()), '[]');
end $$;
revoke all on function public.lock_state(), public.company_locks(uuid) from public, anon;
grant execute on function public.lock_state(), public.company_locks(uuid) to authenticated;
drop function if exists public.lock_until(uuid, uuid);   -- 0339: counted failures from every address

-- the start of the app learns it with the two-step state (no extra request)
create or replace function public.mfa_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('enrolled', exists(select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified'),
                            'aal', coalesce(auth.jwt()->>'aal', 'aal1'), 'required', public.mfa_required_me())
         || case when exists(select 1 from public.lock_mine()) then jsonb_build_object('lock', public.lock_state()) else '{}'::jsonb end
$$;
revoke all on function public.mfa_state() from public, anon;
grant execute on function public.mfa_state() to authenticated;

/* ================= D. the board from «ريادة» ================= */
-- 0307 rewrote gov_cos() (who is the secretariat) without the plan check of 0242, so the database had stopped refusing. gov_cos() stays
-- «who», because audit plans, the risk appetite, policies and the report pack use it on every plan; the plan is checked by these sets:
create or replace function public.board_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select c from public.gov_cos() c where public.tier_ok(c, 'riyada') $$;
create or replace function public.board_read_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select c from public.gov_read_cos() c where public.tier_ok(c, 'riyada') $$;
create or replace function public.board_top_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select c from public.gov_cos() c where public.tier_ok(c, 'enterprise') $$;
create or replace function public.board_top_read_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select c from public.gov_read_cos() c where public.tier_ok(c, 'enterprise') $$;
revoke all on function public.board_cos(), public.board_read_cos(), public.board_top_cos(), public.board_top_read_cos() from public, anon;
grant execute on function public.board_cos(), public.board_read_cos(), public.board_top_cos(), public.board_top_read_cos() to authenticated;

create or replace function public.share_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select public.legal_dept_cos() union select public.board_cos() $$;
create or replace function public.share_read_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select public.legal_dept_read_cos() union select public.board_read_cos() $$;
create or replace function public.strat_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select public.board_top_cos() union select c from public.role_cos(array['owner']) c where public.tier_ok(c, 'enterprise') $$;
-- the boards I sit on (the member's portal)
create or replace function public.my_gov_bodies() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.body_id from public.gov_members m where m.user_id = (select auth.uid()) and (m.until is null or m.until >= public.riyadh_today()) and public.tier_ok(m.company_id, 'riyada') $$;

do $$
declare f text; src text; r record; q text; w text; t text;
begin
  -- the board's functions: the same people, now with the plan
  foreach f in array array['gov_alerts','gov_annual_report','gov_attendance_stats','gov_charter_approve','gov_disc_link','gov_disc_register','gov_disc_revoke','gov_eval_results',
      'gov_exec_set','gov_extra_alerts','gov_indep_save','gov_invite_notices','gov_invite_notified','gov_invite_send','gov_legal_dates','gov_member_link','gov_member_link_mail',
      'gov_member_record','gov_member_register','gov_minutes_circulate','gov_minutes_correct','gov_minutes_finalize','gov_minutes_state','gov_minutes_version','gov_otp_set',
      'gov_party_related','gov_resolution_progress','gov_rpt_activity','gov_share_notice','gov_share_notice_list','gov_share_quorum','gov_share_vote','gov_vote_close','gov_vote_open',
      'gov27_bell','strat_review_to_meeting', 'gov_remun_cancel','gov_remun_line_set','gov_remun_list','gov_remun_prepare','gov_remun_rule_set'] loop
    for r in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f loop
      src := pg_get_functiondef(r.oid);
      if src !~ '\mgov_(read_)?cos\(' then
        if src ~ '\mboard_(top_)?(read_)?cos\(' then continue; end if;   -- done by an earlier run of this file
        raise exception '0359: % does not check gov_cos', f; end if;
      t := case when f like 'gov\_remun\_%' then 'board_top' else 'board' end;
      src := replace(replace(src, 'public.gov_cos()', 'public.' || t || '_cos()'), 'public.gov_read_cos()', 'public.' || t || '_read_cos()');
      if f = 'gov_remun_list' then   -- finance's reading of the runs too
        q := 'coalesce(public.fin_can(p_company, ''je''), false)';
        if position(q in src) = 0 then raise exception '0359: gov_remun_list'; end if;
        src := replace(src, q, q || ' and public.tier_ok(p_company, ''enterprise'')');
      elsif f = 'gov27_bell' then    -- no reminder about a page the plan does not open
        if position('ow := p_company in (select public.role_cos(array[''owner'']))' in src) = 0 or position('fin := coalesce(public.fin_can(p_company, ''jepost''), false)' in src) = 0
           or position('case when emp is null then' in src) = 0 then raise exception '0359: gov27_bell'; end if;
        src := replace(src, 'ow := p_company in (select public.role_cos(array[''owner'']))', 'ow := p_company in (select public.role_cos(array[''owner''])) and public.tier_ok(p_company, ''enterprise'')');
        src := replace(src, 'fin := coalesce(public.fin_can(p_company, ''jepost''), false)', 'fin := coalesce(public.fin_can(p_company, ''jepost''), false) and public.tier_ok(p_company, ''enterprise'')');
        src := replace(src, 'case when emp is null then', 'case when emp is null or not public.tier_ok(p_company, ''enterprise'') then');
      elsif f = 'gov_annual_report' then   -- pay and strategy only where the plan opens them
        if position('where r.company_id = p_company and r.status in (''approved'',''posted'')' in src) = 0 or position('where p.company_id = p_company and p.status = ''approved''' in src) = 0 then raise exception '0359: gov_annual_report'; end if;
        src := replace(src, 'where r.company_id = p_company and r.status in (''approved'',''posted'')', 'where r.company_id = p_company and public.tier_ok(p_company, ''enterprise'') and r.status in (''approved'',''posted'')');
        src := replace(src, 'where l.member_id = g.id and r.status in (''approved'',''posted'')', 'where l.member_id = g.id and public.tier_ok(p_company, ''enterprise'') and r.status in (''approved'',''posted'')');
        src := replace(src, 'where p.company_id = p_company and p.status = ''approved''', 'where p.company_id = p_company and public.tier_ok(p_company, ''enterprise'') and p.status = ''approved''');
      end if;
      execute src;
    end loop;
  end loop;
  -- and its tables' policies (the audit, risk, policy and quarterly-review tables keep gov_cos: they are on every plan)
  for r in select * from pg_policies where schemaname = 'public' and (tablename like 'gov\_%' or tablename = 'doa_rules')
            and (coalesce(qual, '') || coalesce(with_check, '')) ~ '\mgov_(read_)?cos\(' loop
    t := case when r.tablename = 'doa_rules' or r.tablename like 'gov\_remun\_%' then 'board_top' else 'board' end;
    q := regexp_replace(r.qual, '\mgov_(read_)?cos\(\) AS gov_(read_)?cos', t || '_\1cos()', 'g'); w := regexp_replace(r.with_check, '\mgov_(read_)?cos\(\) AS gov_(read_)?cos', t || '_\1cos()', 'g');
    if (coalesce(q, '') || coalesce(w, '')) ~ '\mgov_(read_)?cos\(' then raise exception '0359: policy % on %', r.policyname, r.tablename; end if;
    execute format('alter policy %I on public.%I', r.policyname, r.tablename) || coalesce(' using (' || q || ')', '') || coalesce(' with check (' || w || ')', '');
  end loop;
end $$;
drop policy if exists doa_read on public.doa_rules;
create policy doa_read on public.doa_rules for select using (company_id in (select public.my_cos()) and company_id in (select public.tier_cos('enterprise')));

-- what a definer function writes is checked too (a member's vote, a run's approval): new records need the plan
create or replace function public.board_tier_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin perform public.tier_need(new.company_id, tg_argv[0]); return new; end $$;
revoke all on function public.board_tier_guard() from public, anon, authenticated;
do $$ declare t text; begin
  foreach t in array array['gov_bodies','gov_members','gov_meetings','gov_resolutions','gov_votes','gov_docs','gov_evaluations','gov_rpt'] loop
    execute format('drop trigger if exists board_tier_guard on public.%I', t);
    execute format('create trigger board_tier_guard before insert on public.%I for each row execute function public.board_tier_guard(''riyada'')', t);
  end loop;
  foreach t in array array['doa_rules','strat_plans','gov_remun_rules'] loop
    execute format('drop trigger if exists board_tier_guard on public.%I', t);
    execute format('create trigger board_tier_guard before insert on public.%I for each row execute function public.board_tier_guard(''enterprise'')', t);
  end loop;
end $$;
drop trigger if exists board_tier_guard on public.gov_remun_runs;
create trigger board_tier_guard before insert or update of status on public.gov_remun_runs for each row execute function public.board_tier_guard('enterprise');
do $$ declare src text := pg_get_functiondef('public.doa_apply(uuid)'::regprocedure); a text := 'raise exception ''للمالك ومدير النظام فقط'' using errcode = ''42501''; end if;'; begin
  if position('tier_need' in src) = 0 then
    if position(a in src) = 0 then raise exception '0359: doa_apply'; end if;
    execute replace(src, a, a || E'\n  perform public.tier_need(p_company, ''enterprise'');'); end if;
end $$;

notify pgrst, 'reload schema';
