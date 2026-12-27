-- The view-only probe (0384). After 40_branch_probe.sql, on its company, whose every table holds rows: somebody the group's owner lets look into it, at
-- everything («all»), tries each table directly and each function a signed-in user may call. Nothing may change, and nothing of the closed files
-- (penalties and investigations, grievances, reports of violations, injuries, legal, board, chat, letters, keys, logs) may come back.
-- The same calls made by its own HR and finance show that they do change things: the probe is not blind.
\set ON_ERROR_STOP 1
\set QUIET 1
reset role;
select set_config('request.jwt.claim.sub', '', false) \g /dev/null
create schema vb;
create table vb.v(k text primary key, id uuid);
insert into vb.v select k, md5('vb' || k)::uuid from unnest(array['va','vs']) k;
insert into auth.users(id, email) select id, k || '@view.test' from vb.v;
insert into vb.v select k, id from pb.v where k in ('co','uo','ux','ug');
select set_config('request.jwt.claim.sub', (select id::text from vb.v where k = 'uo'), false) \g /dev/null
insert into vb.v select 'g', public.group_create((select id from vb.v where k = 'co'), 'مجموعة المسبار');
insert into vb.v select 'pa', public.group_company_create((select id from vb.v where k = 'g'), 'الأم في المسبار', '300000000038453', '1010038405', true);
select set_config('request.jwt.claim.sub', '', false) \g /dev/null
update public.company_subscriptions set status = 'active', plan = 'enterprise', max_employees = 5000, sub_ends = public.riyadh_today() + 300, modules = array['hr','finance','sales','purch','stock','proj'] where company_id in (select id from vb.v where k in ('co','pa'));
insert into public.members(company_id, user_id, role) select p.id, u.id, 'finance' from vb.v p, vb.v u where p.k = 'pa' and u.k in ('va','vs');
delete from public.field_privacy where company_id = (select id from vb.v where k = 'co');   -- nothing hidden by the company itself: the widest view
insert into public.group_delegates(group_id, company_id, user_id, scopes, reason) select g.id, c.id, u.id, case u.k when 'va' then array['all'] else array['sales','purch','stock','proj'] end, 'المسبار' from vb.v g, vb.v c, vb.v u where g.k = 'g' and c.k = 'co' and u.k in ('va','vs');
-- the closed files carry a word that must never come back
create table vb.closed as select c.relname t from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
  and (c.relname in ('penalties','pip_plans','pip_checkins','safety_incidents','exit_interviews','request_attachments','record_notes','survey_responses','api_keys','access_log','audit_log','company_mail_out','staff_password_requests','owner_password_requests','invites','portal_links','csat_requests','agreement_signatures','gift_cards')
    or c.relname ~ '^(grievance|wb_|legal_|law_firm_|gov_|chat_|corr_|face_|dsr_)')
  and c.relname not in ('legal_provisions','legal_entities','corr_types','face_settings','gov_team','legal_team','gov_fees','chat_reads','chat_hits','wb_submit_hits','wb_submit_salt');
do $$ declare r record; q text; begin
  set local session_replication_role = replica;
  for r in select t from vb.closed loop
    select string_agg(format('%I = left(%L, %s)', a.attname, 'سرّ384 سرّ384', case when a.atttypmod > 4 then a.atttypmod - 4 else 100 end), ', ') into q from pg_attribute a where a.attrelid = ('public.' || r.t)::regclass and a.attnum > 0 and not a.attisdropped and a.attgenerated = ''
      and a.atttypid in ('text'::regtype, 'varchar'::regtype) and a.attname !~ '(status|kind|type|state|lang|mode|scope|role|area|severity|category|action|entity|via|to_whom|key|hash|token|path|mime|result|step|no)$'
      and not exists(select 1 from pg_index i where i.indrelid = a.attrelid and i.indisunique and a.attnum = any(i.indkey::int2[]));
    if q is not null then begin execute format('update public.%I set %s', r.t, q); exception when others then raise notice 'vb % %', r.t, sqlerrm; end; end if;
  end loop; end $$;
-- every write that stays is noted, whichever table (the sign-in accounts included)
create function vb.hit() returns trigger language plpgsql security definer set search_path = vb, public as $$
begin
  if coalesce(current_setting('vb.on', true), '') = 'on' and position(' ' || tg_table_name || ' ' in coalesce(current_setting('vb.hits', true), '')) = 0 then
    perform set_config('vb.hits', coalesce(nullif(current_setting('vb.hits', true), ''), ' ') || tg_table_name || ' ', true); end if;
  return null; end $$;
do $$ declare r record; begin
  for r in select c.oid::regclass t from pg_class c where (c.relnamespace = 'public'::regnamespace or c.oid in ('auth.users'::regclass, 'auth.sessions'::regclass, 'auth.mfa_factors'::regclass)) and c.relkind = 'r'
      and c.relname <> all(array['access_log','audit_log','client_errors','server_errors','group_view_opens']) loop   -- the logs themselves
    execute format('create trigger zzz_vb after insert or update or delete on %s for each row execute function vb.hit()', r.t); end loop; end $$;

-- ===== the tables =====
create table vb.tout(tbl text, who text, op text, got text);
create function vb.trun(p_who text) returns void language plpgsql as $$
declare r record; op text; q text; n int; c text; u text := (select id::text from vb.v where k = p_who);
begin
  for r in select * from pb.trow where rid is not null loop
    select quote_ident(a.attname) into c from pg_attribute a where a.attrelid = ('public.' || r.tbl)::regclass and a.attnum > 0 and not a.attisdropped and a.attgenerated = '' and has_column_privilege('authenticated', a.attrelid, a.attnum, 'update') order by a.attnum desc limit 1; if not found then c := null; end if;
    foreach op in array array['see','upd','del','ins'] loop
      q := case op when 'see' then format('select count(*) from public.%I x where ctid = $1', r.tbl) when 'upd' then format('update public.%I set %s = %s where ctid = $1', r.tbl, c, c) when 'del' then format('delete from public.%I where ctid = $1', r.tbl)
        else format('insert into public.%I(%s) select %s from jsonb_populate_record(null::public.%I, $2)', r.tbl, r.cols, r.cols, r.tbl) end;
      continue when op = 'upd' and c is null;
      begin
        perform set_config('request.jwt.claim.sub', u, true); perform public.group_view_open((select id from vb.v where k = 'co'));
        set local role authenticated;
        if op = 'see' then execute q into n using r.rid; else execute q using r.rid, r.j || case when jsonb_typeof(r.j->'id') = 'string' then jsonb_build_object('id', gen_random_uuid()) else '{}' end; get diagnostics n = row_count; end if;
        raise exception using errcode = 'ZZ001', message = case when n > 0 then 'DONE' else 'none' end;
      exception when sqlstate 'ZZ001' then insert into vb.tout values (r.tbl, p_who, op, sqlerrm); when insufficient_privilege then insert into vb.tout values (r.tbl, p_who, op, 'refused'); when others then insert into vb.tout values (r.tbl, p_who, op, 'E:' || sqlerrm); end;
    end loop;
  end loop;
end $$;
-- the rows of 40 may have moved since they were made
do $$ declare r record; x tid; begin for r in select * from pb.trow where rid is not null and j ? 'id' and j->>'id' ~ '^[0-9a-f-]{36}$' loop execute format('select ctid from public.%I where id = $1', r.tbl) into x using (r.j->>'id')::uuid; update pb.trow set rid = x where tbl = r.tbl and own = r.own and x is not null; end loop; end $$;
do $$ begin perform vb.trun('va'); perform vb.trun('vs'); end $$;
select t.ok(x.l is null, 'view only (0384): no table takes a write from him, tried one by one', x.l) from (select string_agg(distinct tbl || ' ' || op || ' ' || who || ' ' || got, E'\n') l from vb.tout where op <> 'see' and got not in ('refused', 'none')) x;
select t.ok(x.l is null, 'view only (0384): the closed files are not among what he reads', x.l) from (select string_agg(distinct tbl || ' ' || who, ' ') l from vb.tout where op = 'see' and got = 'DONE' and tbl in (select t from vb.closed)) x;
select t.ok((select count(distinct tbl) > 150 from vb.tout where op = 'see' and got = 'DONE' and who = 'va') and (select count(distinct tbl) > 600 from vb.tout), 'view only (0384): and he does read the rest', (select count(distinct tbl) filter (where op = 'see' and got = 'DONE' and who = 'va') || ' of ' || count(distinct tbl) from vb.tout));
select t.ok(not exists(select 1 from vb.tout where who = 'vs' and op = 'see' and got = 'DONE' and tbl in ('employees','payroll_runs','contracts','requests','journal_entries','candidates','salary_history')), 'view only (0384): sales, purchasing, stock and projects show neither staff nor books');

-- ===== the functions =====
create table vb.out(fn text, who text, rec text, wrote text, leak boolean, got text);
create function vb.run(p_who text[], p_like text default '.') returns void language plpgsql as $$
declare f record; w text; r record; q text; res text; yes text; h text; me text;
begin
  for f in select p.oid, p.proname, p.prosrc, p.proretset, pg_get_function_identity_arguments(p.oid) ar from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype
             and has_function_privilege('authenticated', p.oid, 'execute') and p.proname ~ p_like and p.proname <> 'group_view_open' order by p.proname loop
    foreach w in array p_who loop
      me := (select id::text from vb.v where k = w);
      foreach yes in array case when f.ar ~ '\mboolean\M' then array['true', 'false'] else array['true'] end loop
        perform set_config('pb.yes', yes, false);
        for r in select x.tbl, x.id from (select z.tbl, z.id, position(z.tbl in f.prosrc) o from pb.rec z where not z.own and z.id is not null and f.prosrc ~ ('public\.' || z.tbl || '\M') and (f.ar ~ 'uuid' or f.ar ~ 'jsonb') order by o limit 4) x union all select null, null loop
          q := 'select ' || case when f.proretset then 'string_agg(to_jsonb(x)::text, '','')' else 'max(to_jsonb(x)::text)' end || format(' from public.%I(', f.proname) || coalesce(pb.args(f.oid, 'far', r.id), '') || ') x';
          h := null;
          begin
            perform set_config('request.jwt.claim.sub', me, true); perform set_config('waad.vw', '', true); perform set_config('waad.vw_me', '', true); perform set_config('waad.vw_rows', '', true);
            if w in ('va', 'vs') then perform public.group_view_open((select id from vb.v where k = 'co')); end if;
            perform set_config('vb.hits', '', true); perform set_config('vb.on', 'on', true);
            set local role authenticated;
            execute q into res;
            h := btrim(current_setting('vb.hits', true));
            raise exception using errcode = 'ZZ001';
          exception when sqlstate 'ZZ001' then insert into vb.out values (f.proname, w, r.tbl, nullif(h, ''), position('سرّ384' in coalesce(res, '')) > 0, left(res, 200));
            when others then insert into vb.out values (f.proname, w, r.tbl, null, position('سرّ384' in sqlerrm) > 0, 'E:' || sqlstate || ':' || left(sqlerrm, 160)); end;
        end loop;
      end loop;
    end loop;
  end loop;
end $$;
do $$ begin perform vb.run(array['va', 'ux', 'ug']); end $$;
select t.ok(x.l is null, 'view only (0384): no function changes a row for him, whatever it is given', x.l) from (select string_agg(distinct fn || ' -> ' || wrote, E'\n') l from vb.out where who = 'va' and wrote is not null
  -- of the person himself: his password, codes, devices, notifications and sign-in; a new company of his own; a call of the law firm that nobody answered in a minute is over for everyone; words the system looked up
  and fn <> all('{password_changed,pw_record,mfa_recovery_use,push_subscribe,push_test_me,notif_prefs_set,login_note,member_password_help,staff_password_help,create_company,law_call_incoming,company_by_code}'::text[])
  and btrim(replace(replace(wrote, 'fs_lines', ''), 'fin_settings', '')) <> '') x;   -- the default lines of the statements and the row of finance settings, made by the system when they are read the first time
select t.ok((select count(distinct fn) > 150 from vb.out where who in ('ux', 'ug') and wrote is not null), 'view only (0384): the same calls do change rows for its own HR and finance', (select count(distinct fn)::text from vb.out where who in ('ux', 'ug') and wrote is not null));
select t.ok(x.l is null, 'view only (0384): no function gives him a word of the closed files', x.l) from (select string_agg(distinct fn || ': ' || left(got, 120), E'\n') l from vb.out where who = 'va' and leak) x;
select t.ok((select count(distinct fn) > 500 from vb.out where who = 'va' and got not like 'E:%'), 'view only (0384): and most of what reads does answer him', (select count(distinct fn)::text from vb.out where who = 'va' and got not like 'E:%'));
-- only a SECURITY INVOKER function would stand between him and a table without the note of the guard: these two are known to it
select t.ok(x.l is null, 'view only (0384): no other function writes with the caller''s own rights', x.l) from (select string_agg(p.proname, ' ') l from pg_proc p where p.pronamespace = 'public'::regnamespace and not p.prosecdef and has_function_privilege('authenticated', p.oid, 'execute')
  and p.prosrc ~* '\m(insert\s+into|update\s+public|delete\s+from)\M' and p.proname <> 'save_with_files') x;
select t.ok(x.l is null, 'view only (0384): every table carries one of the two guards, or is a technical log', x.l) from (select string_agg(c.relname, ' ') l from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname <> all(public.view_open_tables())
  and not exists(select 1 from pg_trigger g where g.tgrelid = c.oid and g.tgname in ('a0_ro_guard', 'a0_view_guard'))) x;
select set_config('request.jwt.claim.sub', '', false) \g /dev/null
select format('%s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) as summary from t.results \gset
\warn :summary
