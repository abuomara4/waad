-- The branch probe (0366): every definer function a signed-in user may call is called by people limited to one branch, once with a person,
-- a member, a branch or a record of ANOTHER branch and once with one that does not exist. The two answers must be the same, or the first a
-- refusal (42501). Whatever differs reads or writes past the branch limit. A new function without the check fails here.
reset role;
create schema if not exists pb;
create table pb.v(k text primary key, id uuid);
insert into pb.v select k, gen_random_uuid() from unnest(array['uo','uh','uf','um','ua','ut','ux','uc']) k;   -- owner, limited HR, finance, manager, accountant; the target; HR without a limit; a colleague of his own branch
insert into auth.users(id, email) select id, k || '@probe.test' from pb.v;
select set_config('request.jwt.claim.sub', (select id::text from pb.v where k = 'uo'), false) \g /dev/null
insert into pb.v select 'co', public.create_company('منشأة المسبار', '300000000036643', '1010036604');
update public.company_subscriptions set status = 'active', plan = 'enterprise', max_employees = 5000, sub_ends = public.riyadh_today() + 300, modules = array['hr','finance','sales','purch','stock','proj'] where company_id = (select id from pb.v where k = 'co');
insert into pb.v select 'bt', gen_random_uuid() union all select 'bm', gen_random_uuid();
insert into public.branches(id, company_id, code, name) select b.id, c.id, upper(b.k), 'فرع ' || b.k from pb.v b, pb.v c where b.k in ('bt','bm') and c.k = 'co';
insert into pb.v select k, gen_random_uuid() from unnest(array['et','eb','eh','ef','em','ea','ec']) k;   -- et: the target; eb: his colleague and manager
insert into public.employees(id, company_id, emp_no, full_name, full_name_en, national_id, hire_date, basic, housing, iban, phone, email, is_saudi, nationality, gosi_new, branch_id, probation_end)
select e.id, c.id, 'PB' || upper(e.k), case e.k when 'et' then 'زاهر المستهدف' else 'زميل ' || e.k end, case e.k when 'et' then 'Zaher Target' end, '20' || lpad((ascii(right(e.k, 1)) * 7919)::text, 8, '0'), public.riyadh_today() - 700, 7331, 1000,
       'SA' || lpad((ascii(right(e.k, 1)) * 104729)::text, 22, '0'), '05' || lpad((ascii(right(e.k, 1)) * 7907)::text, 8, '0'), e.k || '@probe.test', false, 'EG', false, (select id from pb.v where k = case when e.k in ('et','eb') then 'bt' else 'bm' end), null
  from pb.v e, pb.v c where e.k in ('et','eb','eh','ef','em','ea','ec') and c.k = 'co';
update public.employees set manager_id = (select id from pb.v where k = 'eb') where id = (select id from pb.v where k = 'et');
update public.employees set manager_id = (select id from pb.v where k = 'em') where id = (select id from pb.v where k = 'ec');
insert into public.members(company_id, user_id, role, employee_id, branches, branch_strict)
select c.id, u.id, case u.k when 'uh' then 'hr' when 'uf' then 'finance' when 'um' then 'manager' when 'ux' then 'hr' else 'accountant' end, (select id from pb.v where k = 'e' || right(u.k, 1) and u.k <> 'ux'),
       case when u.k not in ('ut','ux','uc') then array[(select id from pb.v where k = 'bm')] end, u.k in ('uh','uf')
  from pb.v u, pb.v c where u.k in ('uh','uf','um','ua','ut','ux','uc') and c.k = 'co';
do $$ declare p text; begin   -- the accountant holds every permission
  for p in select distinct perm from public.finance_permissions loop
    begin insert into public.member_perms(company_id, user_id, perm) select c.id, u.id, p from pb.v u, pb.v c where u.k = 'ua' and c.k = 'co' on conflict do nothing; exception when others then null; end; end loop; end $$;

-- the last file of the suite: the database is thrown away after it, so a made-up record need not satisfy the checks
do $$ declare r record; begin for r in select conrelid::regclass t, conname from pg_constraint where contype = 'c' and connamespace = 'public'::regnamespace and conrelid <> 0 loop execute format('alter table %s drop constraint %I', r.t, r.conname); end loop; end $$;
-- one record of the target (or of his branch) in every table that has an employee, a user or a branch
create table pb.rec(tbl text, id uuid, own boolean not null default false);
create function pb.fill(p_own boolean) returns void language plpgsql as $$
declare e_ text := case when p_own then 'ec' else 'et' end; u_ text := case when p_own then 'uc' else 'ut' end; b_ text := case when p_own then 'bm' else 'bt' end; t text; col record; cols text; vals text; idv uuid; k text; try int;
begin
  set local session_replication_role = replica;
  for t in select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname in ('payroll_runs','review_cycles','salary_reviews','bonus_plans','wage_weeks','pay_oc_runs')   -- the runs first: their lines name them
    union all select x.relname from (select c.oid, c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname not in ('employees','members','branches','companies','company_subscriptions')
             and exists(select 1 from pg_attribute a where a.attrelid = c.oid and a.attname in ('company_id', 'employee_id') and not a.attisdropped)
             and exists(select 1 from pg_policies z where z.schemaname = 'public' and z.tablename = c.relname and z.qual ~ 'scoped_')   -- the tables whose own rule is by branch; the others he sees by design
             and exists(select 1 from pg_attribute a where a.attrelid = c.oid and a.atttypid = 'uuid'::regtype and a.attname ~ '(^|_)(emp|employee_id|employee|branch_id|branch|user_id|driver_id|assignee|holder_id)$' and not a.attisdropped) order by 2) x loop
    for try in 1..2 loop   -- the second time with the last allowed word of a check instead of the first
      cols := ''; vals := ''; idv := gen_random_uuid();
      for col in select a.attname n, format_type(a.atttypid, null) ty, a.attnotnull nn, a.atthasdef or a.attidentity <> '' df, a.attgenerated <> '' gen from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attnum > 0 and not a.attisdropped order by a.attnum loop
        continue when col.gen;
        k := case when col.n = 'id' and col.ty = 'uuid' then quote_literal(idv) || '::uuid' when col.n = 'company_id' then '(select id from pb.v where k = ''co'')'
          when col.ty = 'uuid' and col.n ~ '(^|_)(emp|employee_id|employee|driver_id|holder_id)$' then format('(select id from pb.v where k = %L)', e_)
          when col.ty = 'uuid' and col.n ~ '(^|_)(user_id|user|assignee)$' then format('(select id from pb.v where k = %L)', u_) when col.ty = 'uuid' and col.n ~ '(^|_)(branch_id|branch)$' then format('(select id from pb.v where k = %L)', b_)
          when col.nn and not col.df then case when col.ty = 'uuid' then coalesce((select quote_literal(z.id) || '::uuid' from pg_constraint fk join pg_class ft on ft.oid = fk.confrelid join pb.rec z on z.tbl = ft.relname and z.own = p_own where fk.contype = 'f' and fk.conrelid = ('public.' || t)::regclass and fk.conkey = array[(select a2.attnum from pg_attribute a2 where a2.attrelid = fk.conrelid and a2.attname = col.n)] limit 1), 'gen_random_uuid()')
            when col.ty in ('text', 'character varying') then coalesce((select quote_literal(m[1]) from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '\m' || col.n || ' = ANY \(+ARRAY\[(?:''[^'']+''::text, )*?''([^'']+)''', '') m where c.conrelid = ('public.' || t)::regclass and c.contype = 'c' limit 1), quote_literal('سجل المسبار'))
            when col.ty = 'date' then 'public.riyadh_today() - 5' when col.ty like 'timestamp%' then 'now()' when col.ty in ('jsonb', 'json') then case when try = 1 then '''[]''' else '''{}''' end || '::jsonb' when col.ty = 'boolean' then 'true' when col.ty like '%[]' then '''{}''' when col.ty like 'time%' then 'time ''08:00''' when col.ty = 'inet' then '''127.0.0.1''::inet'
            when col.n = 'year' then extract(year from public.riyadh_today())::text when col.n = 'month' then extract(month from public.riyadh_today())::text else '1' end end;
        if k is not null then cols := cols || ',' || quote_ident(col.n); vals := vals || ',' || k; end if;
      end loop;
      begin
        execute format('insert into public.%I(%s) select %s', t, substr(cols, 2), substr(vals, 2));
        if exists(select 1 from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attname = 'id' and a.atttypid = 'uuid'::regtype) then insert into pb.rec values (t, idv, p_own); end if;
        exit;
      exception when others then if try = 2 then insert into pb.rec values (t || ' - ' || left(sqlerrm, 80), null, p_own); end if; end;
    end loop;
  end loop;
end $$;
select pb.fill(false), pb.fill(true) \g /dev/null
-- which rows a call changes: the target's or his branch's
create function pb.hit() returns trigger language plpgsql security definer set search_path = pb, public as $$
declare j jsonb := to_jsonb(case when tg_op = 'DELETE' then old else new end) || jsonb_build_object('_o', case when tg_op = 'UPDATE' then to_jsonb(old) end); s text := j::text; begin
  if coalesce(current_setting('pb.on', true), '') = 'on' and s ~ current_setting('pb.re', true) then perform set_config('pb.hits', coalesce(current_setting('pb.hits', true), '') || ' ' || tg_table_name, true); end if;
  return null; end $$;
do $$ declare t text; begin for t in select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
   and exists(select 1 from pg_attribute a where a.attrelid = c.oid and a.atttypid = 'uuid'::regtype and a.attname ~ '(emp|employee|branch|user|driver|holder|assignee)' and not a.attisdropped)
   and c.relname !~ '(audit|access_log)' loop execute format('create trigger zzz_pb after insert or update or delete on public.%I for each row execute function pb.hit()', t); end loop; end $$;

create function pb.call(q text) returns text language plpgsql as $$
declare r text; h text;
begin
  begin
    perform set_config('pb.hits', '', true);
    execute q into r;
    h := current_setting('pb.hits', true);
    raise exception using errcode = 'ZZ001', message = case when coalesce(r, '') ~ '^("?"?|null|\[\]|\{\}|false|0)$' then '' else r end || case when h <> '' then ' WROTE' || h else '' end;
  exception when sqlstate 'ZZ001' then return 'R:' || sqlerrm; when others then return 'E:' || sqlstate || ':' || sqlerrm; end;
end $$;
-- the answer without ids and moments
create function pb.norm(t text) returns text language sql immutable as $$ select regexp_replace(regexp_replace(regexp_replace(replace(t, 'PBNO', 'PBET'), '\m[0-9a-f]{32,64}\M', 'KEY', 'g'), '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', 'ID', 'g'), '\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d(\.\d+)?', 'TS', 'g') $$;

-- the arguments of a function: far = the target, own = a colleague of the caller's own branch, none = ids that do not exist. p_rec: the record tried for the ids that are neither a person, a member nor a branch
create function pb.args(o oid, p_mode text, p_rec uuid) returns text language sql as $$
  with v as (select v0.k, case when p_mode = 'far' or v0.k = 'co' then v0.id when p_mode = 'own' then (select o1.id from pb.v o1 where o1.k = case v0.k when 'et' then 'ec' when 'ut' then 'uc' when 'bt' then 'bm' else v0.k end) else md5(v0.k || 'none')::uuid end id from pb.v v0),
  js as (select p.prosrc s, (select 'jsonb_build_object(' || coalesce(string_agg(quote_literal(m) || ',' || case when m ~ '(^|_)(emp|employee|employee_id|emp_id|driver|holder|to_emp)$' then '(' || quote_literal((select id from v where k = 'et')) || ')'
        when m ~ '(^|_)(user|user_id|uid)$' then quote_literal((select id from v where k = 'ut')) when m ~ '(^|_)(branch|branch_id)$' then quote_literal((select id from v where k = 'bt')) when m = 'emp_no' then case p_mode when 'far' then '''PBET''' when 'own' then '''PBEC''' else '''PBNO''' end
        when m in ('id', 'request', 'ticket') then quote_literal(coalesce(case when p_mode <> 'none' then p_rec else md5('rec')::uuid end, md5('rec')::uuid)) when m ~ '(on|date|from|to|due|start|end)$' then 'public.riyadh_today()::text' when m ~ '(amount|qty|days|hours|price|value|n|rate|min)$' then '''1''' else quote_literal('سبب كاف للتجربة') end, ','), '') || ')'
        from (select distinct x[1] m from regexp_matches(p.prosrc, '->>?\s*''([a-z_]+)''', 'g') x limit 45) z) obj from pg_proc p where p.oid = o)
  select string_agg(case
     when t = 'uuid' and n ~ '^(p_company|p_co|c|p_c|p_cid)$' then quote_literal((select id from v where k = 'co')) || '::uuid'
     when p_mode = 'bare' and t in ('uuid', 'uuid[]', 'text', 'date', 'boolean') then 'null::' || t   -- as a screen opens: nothing chosen yet
     when t = 'uuid' and (n ~ '(emp|manager|driver|assignee|assigned|recipient|custodian|holder|buddy|writer|rep|by|with|for)$' or n ~ 'employee') then quote_literal((select id from v where k = 'et')) || '::uuid'
     when t = 'uuid' and n ~ '(user|member|maker|agent)$' then quote_literal((select id from v where k = 'ut')) || '::uuid'
     when t = 'uuid' and n ~ 'branch' then quote_literal((select id from v where k = 'bt')) || '::uuid'
     when t = 'uuid' then quote_literal(case when p_mode <> 'none' then coalesce(p_rec, md5('rec')::uuid) else md5('rec')::uuid end) || '::uuid'
     when t = 'uuid[]' and n ~ 'branch' then 'array[' || quote_literal((select id from v where k = 'bt')) || ']::uuid[]' when t = 'uuid[]' and n ~ 'user|member' then 'array[' || quote_literal((select id from v where k = 'ut')) || ']::uuid[]'
     when t = 'uuid[]' and p_rec is not null and n !~ 'emp|staff|people|rater' then 'array[' || quote_literal(case when p_mode <> 'none' then p_rec else md5('rec')::uuid end) || ']::uuid[]' when t = 'uuid[]' then 'array[' || quote_literal((select id from v where k = 'et')) || ']::uuid[]'
     when t = 'jsonb' then case when (select s from js) ~ ('jsonb_array_(elements|length)\((coalesce\()?' || n || '\M') then 'jsonb_build_array(' || (select obj from js) || ')' else (select obj from js) end
     when t = 'date' and n ~ 'from|start' then '(public.riyadh_today() - 20)' when t = 'date' then 'public.riyadh_today()' when t ~ '^timestamp' then 'now()::' || t when t ~ '^time' then '''09:00''::' || t
     when t = 'boolean' then 'true' when t = 'integer' and n ~ 'year' then extract(year from public.riyadh_today())::text when t = 'integer' and n ~ 'month' then extract(month from public.riyadh_today())::text when t in ('integer','bigint','numeric','smallint','double precision') then '1'
     when t = 'text' and n ~ 'email' then '''pb@probe.test''' when t = 'text' and n ~ 'pass' then '''Abcd-1234567''' when t = 'text' and n ~ 'pin' then '''4826''' when t = 'text' and n ~ '^p_role$' then '''employee''' when t = 'text' then quote_literal('سبب كاف للتجربة') else 'null::' || t end, ', ' order by i)
  from (select u.t, u.i, coalesce(p.proargnames[u.i], '') n from pg_proc p, lateral (select format_type(x.t, null) t, x.i from unnest(p.proargtypes::oid[]) with ordinality x(t, i)) u where p.oid = o) z $$;

create table pb.out(fn text, who text, rec text, verdict text, got text, base text);
create function pb.run(p_who text[] default array['uh','uf','um','ua'], p_like text default '.') returns void language plpgsql as $$
declare f record; w text; r record; a text; b text; q text; set_ boolean; n int; ref boolean;
begin
  perform set_config('pb.re', (select string_agg(id::text, '|') from pb.v where k in ('et','ut','bt')), false);
  for f in select p.oid, p.proname, p.prosrc, p.proretset, pg_get_function_identity_arguments(p.oid) ar from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype
             and has_function_privilege('authenticated', p.oid, 'execute') and p.proname ~ p_like and exists(select 1 from unnest(p.proargtypes::oid[]) t where format_type(t, null) in ('uuid', 'uuid[]', 'jsonb')) order by p.proname loop
    foreach w in array p_who loop
      perform set_config('request.jwt.claim.sub', (select id::text from pb.v where k = w), false);
      perform set_config('pb.on', 'off', false);
      n := 0;
      for r in select x.tbl, x.id from (select z.tbl, z.id, position(z.tbl in f.prosrc) o from pb.rec z where not z.own and z.id is not null and f.prosrc ~ ('public\.' || z.tbl || '\M')
                   and (f.ar ~ '\mp_(?!company|emp|user|branch|employee|member)[a-z_]+ uuid' or f.ar ~ 'jsonb') order by o limit 3) x union all select null, null where not exists(select 1 from pb.rec z where not z.own and z.id is not null and f.prosrc ~ ('public\.' || z.tbl || '\M') and (f.ar ~ '\mp_(?!company|emp|user|branch|employee|member)[a-z_]+ uuid' or f.ar ~ 'jsonb')) loop
        q := 'select ' || case when f.proretset then 'string_agg(to_jsonb(x)::text, '','')' else 'max(to_jsonb(x)::text)' end || format(' from public.%I(', f.proname);
        perform set_config('pb.on', 'on', false);
        a := pb.norm(pb.call(q || pb.args(f.oid, 'far', r.id) || ') x')); b := case when a ~ '^E:42501|خارج فروعك|ليس في فروعك' then '' else pb.norm(pb.call(q || pb.args(f.oid, 'none', r.id) || ') x')) end;
        perform set_config('pb.on', 'off', false);
        insert into pb.out values (f.proname, w, r.tbl, case when a ~ '^E:42501|خارج فروعك|ليس في فروعك' then 'refused' when a ~ (select 'زاهر المستهدف|Zaher Target|\mPBET\M|' || national_id || '|' || iban || '|' || phone from public.employees where emp_no = 'PBET') then 'LISTS' when a ~ '^R:.* WROTE| WROTE' then 'OPEN' when a = 'R:' and b ~ '^(R:$|E:)' then 'empty' when a = b and a ~ '^E:' then 'same error' when a = b then 'same' else 'OPEN' end, case when a ~ 'زاهر|Zaher|PBET' then substr(a, greatest(1, regexp_instr(a, 'زاهر|Zaher|PBET') - 120), 260) else left(a, 300) end, left(b, 200));
      end loop;
    end loop;
  end loop;
end $$;

create table pb.good(fn text, who text, rec text, got text);
create function pb.run_own(p_who text[] default array['uh','uf','um','ua'], p_like text default '.') returns void language plpgsql as $$
declare f record; w text; r record; a text;
begin
  perform set_config('pb.on', 'off', false);
  for f in select p.oid, p.proname, p.prosrc, p.proretset, pg_get_function_identity_arguments(p.oid) ar from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype
             and has_function_privilege('authenticated', p.oid, 'execute') and p.proname ~ p_like order by p.proname loop
    foreach w in array p_who loop
      perform set_config('request.jwt.claim.sub', (select id::text from pb.v where k = w), false);
      for r in select x.tbl, x.id from (select z.tbl, z.id, position(z.tbl in f.prosrc) o from pb.rec z where z.own and z.id is not null and f.prosrc ~ ('public\.' || z.tbl || '\M')
                   and (f.ar ~ '\mp_(?!company|emp|user|branch|employee|member)[a-z_]+ uuid' or f.ar ~ 'jsonb') order by o limit 3) x union all select null, null loop
        a := pb.norm(pb.call('select ' || case when f.proretset then 'string_agg(to_jsonb(x)::text, '','')' else 'max(to_jsonb(x)::text)' end || format(' from public.%I(', f.proname) || coalesce(pb.args(f.oid, 'own', r.id), '') || ') x'));
        insert into pb.good values (f.proname, w, r.tbl, left(a, 300));
      end loop;
      a := pb.norm(pb.call('select ' || case when f.proretset then 'string_agg(to_jsonb(x)::text, '','')' else 'max(to_jsonb(x)::text)' end || format(' from public.%I(', f.proname) || coalesce(pb.args(f.oid, 'bare', null), '') || ') x'));
      insert into pb.good values (f.proname, w, 'bare', left(a, 300));
    end loop;
  end loop;
end $$;
do $$ begin perform pb.run(); perform pb.run_own(); end $$;
-- open on purpose. Colleagues talk, meet and swap shifts across branches, anyone reports an incident anywhere; choosing a colleague by name;
-- «this number is taken» and «not found» in a file name the number he typed; the frame of a round (its name and settings), not its people;
-- a move the owner scheduled is applied on its day; the service times of all tickets follow the company's setting; salary raises by the matrix
-- and payroll differences look only at the people he sees, a round gets only his people added.
select t.ok(x.l is null, 'branch probe (0366): no function answers or changes anything about a person, a user or a record of another branch', x.l) from (
  select string_agg(distinct fn || ' (' || who || ': ' || got || ')', E'\n') l from pb.out where verdict = 'OPEN' and fn <> all('{appt_request,chat_dm,chat_group_new,swap_ask,sec_report,bonus_plan_save,cal_session_create,perf_cycle_progress,job_changes_apply,cs_sla_reapply,merit_apply,payroll_variance,review_cycle_add}'::text[])) x;
select t.ok(x.l is null, 'branch probe (0366): no list names him, except where colleagues are chosen', x.l) from (
  select string_agg(distinct fn || ' (' || who || ')', ' ') l from pb.out where verdict = 'LISTS' and fn <> all('{chat_people,cs_people,delegation_people,member_names,project_people,tender_people,adm_team_list,member_grants_list,import_contracts,import_documents,import_employees,update_employees}'::text[])) x;
-- a call that stopped at another question before the branch (a made-up word, a number) proves nothing: there the text must ask for the branch
select t.ok(x.l is null, 'branch probe (0366): and where the call could not get that far, the function asks for the branch', x.l) from (
  with g as (select p.proname n, string_agg(regexp_replace(p.prosrc, '--[^\n]*', '', 'g'), ' ') s, string_agg(pg_get_function_identity_arguments(p.oid), ' ') a from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' group by 1),
  sc as (select distinct tablename tn from pg_policies where schemaname = 'public' and qual ~ 'scoped_')
  select string_agg(g.n, ' ' order by g.n) l from g where g.n in (select fn from pb.out where verdict in ('same error', 'same'))
    and g.s !~ 'branch_ok|hr4_emp_ok|scoped_emps|branch_scope|scoped_branch|unscoped_cos|_scope_need|_scope_ok|need_all_branches|scoped_wh|wh_ok'
    and (g.a ~ '\mp_[a-z_]*(emp|employee|user|branch|manager|driver|assigned|member)[a-z_]* uuid' or g.s ~ '->>\s*''([a-z_]*_)?(emp|employee|employee_id|user|branch|branch_id|driver|to_emp|assigned)'''
      or g.a ~ '\mp_(?!company)[a-z]+ uuid' and exists(select 1 from sc where g.s ~ ('(from|update|into|join)\s+public\.' || sc.tn || '\M')))
    -- asked by a function, a view or a trigger they go through
    and g.n <> all('{adm_sig,booking_save,dir_issue,gate_log_add,key_save,mpass_save,jd_save,oee_save,party_statement,probation_review_save,request_file,fp_reveal,hire_candidate,trial_balance_full}'::text[])
    -- company-level records, a shop's own till, and those that only name a colleague as responsible, driver, approver or invited
    and g.n <> all('{access_note,appr_submit,asset_details,asset_transfer,bom_cost,candidate_score_save,cheque_return,corr_issue,credit_status,cs_esc_save,cs_problem_save,cs_reg_save,cwip_add_cost,delivery_assign,field_job_save,fleet_trip_request,grc_team_set,headcount_submit,housing_insp_start,ic_bill_make,ic_cn_post,issue_save,it_asset_event,it_audit_scan,kudos_send,maint_save,member_live,ms_bill,oee_prefill,oee_report,offer_save,okr_can_manage,party_netting,perf_cycle_setup,permit_save,petty_claim_decide,policy_ack,portal_repair_decide,pos_return,pos_sale,pos_sale_pts,program_save,project_template_apply,prq_convert,prq_save,purch_appr_rule_save,rd_capitalise,rd_idea_move,room_book_x,slot_add,stock_adjust,stock_issue_project,store_link_set,survey_action_save,swot_save,vendor_stmt_create,vendor_stmt_result,workflow_set2}'::text[])) x;
-- the other half: with a colleague, a record and the branch of his own, or with nothing chosen (as a screen opens), nothing is refused for the
-- branch. Whole-company figures (need_all_branches) and the whole payroll are the exceptions; the rest ask him to name a branch of his.
select t.ok(x.l is null, 'branch probe (0366): on his own branch nobody is told that it is not his', x.l) from (
  select string_agg(distinct g.fn || ' (' || g.who || ': ' || left(g.got, 120) || ')', E'\n') l from pb.good g where g.got ~ 'خارج فروعك|خارج الفروع|على مستوى المنشأة كلها|من فروعك|ليس في فروعك'
     and not exists(select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = g.fn and p.prosrc ~ 'need_all_branches\(')
     and g.fn <> all('{deferred_tax_calc,fx_acct_post,tax_dep_to_book,vat_apport_year_post,payroll_prepare,hse_save,ga_viol_save,member_branches_set}'::text[])) x;
select t.ok((select count(distinct fn) > 400 from pb.good where who = 'uh' and got like 'R:%') and (select count(distinct fn) > 400 from pb.good where who = 'uf' and got like 'R:%'), 'branch probe (0366): and most functions do answer him',
  (select string_agg(who || ' ' || n, ', ') from (select who, count(distinct fn) n from pb.good where got like 'R:%' group by 1) z));
select format('%s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) as summary from t.results \gset
\warn :summary
