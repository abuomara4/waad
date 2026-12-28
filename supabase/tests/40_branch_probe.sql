-- The branch probe (0366): every definer function a signed-in user may call is called by people limited to one branch, once with a person,
-- a member, a branch or a record of ANOTHER branch and once with one that does not exist. The two answers must be the same, or the first a
-- refusal (42501). Whatever differs reads or writes past the branch limit. A new function without the check fails here.
reset role;
create schema if not exists pb;
create table pb.v(k text primary key, id uuid);
insert into pb.v select k, gen_random_uuid() from unnest(array['uo','uh','uf','um','ua','ut','ux','uc','ug']) k;   -- owner, limited HR, finance, manager, accountant; the target; HR and finance without a limit; a colleague of his own branch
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
select c.id, u.id, case u.k when 'uh' then 'hr' when 'uf' then 'finance' when 'ug' then 'finance' when 'um' then 'manager' when 'ux' then 'hr' else 'accountant' end, (select id from pb.v where k = 'e' || right(u.k, 1) and u.k not in ('ux','ug')),
       case when u.k not in ('ut','ux','uc','ug') then array[(select id from pb.v where k = 'bm')] end, u.k in ('uh','uf')
  from pb.v u, pb.v c where u.k in ('uh','uf','um','ua','ut','ux','uc','ug') and c.k = 'co';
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
        when m in ('id', 'request', 'ticket') or p.prosrc ~ ('''' || m || '''(\s*,\s*'''')?\s*\)*::uuid') then quote_literal(coalesce(case when p_mode <> 'none' then p_rec else md5('rec')::uuid end, md5('rec')::uuid)) when m ~ '(on|date|from|to|due|start|end)$' then 'public.riyadh_today()::text' when m ~ '(amount|qty|days|hours|price|value|n|rate|min)$' then '''1''' else quote_literal('سبب كاف للتجربة') end, ','), '') || ')'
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
     when t = 'boolean' then coalesce(nullif(current_setting('pb.yes', true), ''), 'true') when t = 'integer' and n ~ 'year' then extract(year from public.riyadh_today())::text when t = 'integer' and n ~ 'month' then extract(month from public.riyadh_today())::text when t in ('integer','bigint','numeric','smallint','double precision') then '1'
     when t = 'text' and n ~ 'email' then '''pb@probe.test''' when t = 'text' and n ~ 'pass' then '''Abcd-1234567''' when t = 'text' and n ~ 'pin' then '''4826''' when t = 'text' and n ~ '^p_role$' then '''employee''' when t = 'text' then quote_literal('سبب كاف للتجربة') else 'null::' || t end, ', ' order by i)
  from (select u.t, u.i, coalesce(p.proargnames[u.i], '') n from pg_proc p, lateral (select format_type(x.t, null) t, x.i from unnest(p.proargtypes::oid[]) with ordinality x(t, i)) u where p.oid = o) z $$;

create table pb.out(fn text, who text, rec text, verdict text, got text, base text);
create function pb.run(p_who text[] default array['uh','uf','um','ua'], p_like text default '.') returns void language plpgsql as $$
declare f record; w text; r record; a text; b text; q text; ar text; raw text; yes text; ids text := (select string_agg(id::text, '|') from pb.v where k in ('et','ut')) || coalesce('|' || (select string_agg(id::text, '|') from pb.rec where not own and id is not null), '');
begin
  perform set_config('pb.re', ids || '|' || (select id::text from pb.v where k = 'bt'), false);
  for f in select p.oid, p.proname, p.prosrc, p.proretset, pg_get_function_identity_arguments(p.oid) ar from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype
             and has_function_privilege('authenticated', p.oid, 'execute') and p.proname ~ p_like and exists(select 1 from unnest(p.proargtypes::oid[]) t where format_type(t, null) in ('uuid', 'uuid[]', 'jsonb')) order by p.proname loop
    foreach w in array p_who loop
      perform set_config('request.jwt.claim.sub', (select id::text from pb.v where k = w), false);
      perform set_config('pb.on', 'off', false);
     foreach yes in array case when f.ar ~ '\mboolean\M' then array['true', 'false'] else array['true'] end loop   -- a refusal decides as much as an approval
      perform set_config('pb.yes', yes, false);
      for r in select x.tbl, x.id from (select z.tbl, z.id, position(z.tbl in f.prosrc) o from pb.rec z where not z.own and z.id is not null and f.prosrc ~ ('public\.' || z.tbl || '\M')
                   and (f.ar ~ '\mp_(?!company|emp|user|branch|employee|member)[a-z_]+ uuid' or f.ar ~ 'jsonb') order by o limit 5) x union all select null, null where not exists(select 1 from pb.rec z where not z.own and z.id is not null and f.prosrc ~ ('public\.' || z.tbl || '\M') and (f.ar ~ '\mp_(?!company|emp|user|branch|employee|member)[a-z_]+ uuid' or f.ar ~ 'jsonb')) loop
        q := 'select ' || case when f.proretset then 'string_agg(to_jsonb(x)::text, '','')' else 'max(to_jsonb(x)::text)' end || format(' from public.%I(', f.proname);
        perform set_config('pb.on', 'on', false);
        ar := pb.args(f.oid, 'far', r.id); raw := pb.call(q || ar || ') x'); a := pb.norm(raw); b := case when a ~ '^E:42501|خارج فروعك|ليس في فروعك' then '' else pb.norm(pb.call(q || pb.args(f.oid, 'none', r.id) || ') x')) end;
        perform set_config('pb.on', 'off', false);
        insert into pb.out values (f.proname, w, r.tbl, case when a ~ '^E:42501' and r.id is null and f.ar ~ '\mp_(?!company|emp|user|branch|employee|member)[a-z_]+ uuid' then 'unreached' when a ~ '^E:42501|خارج فروعك|ليس في فروعك' then 'refused'
          when raw ~ '^R:' and (raw ~ '\m[eu]t@probe\.test' or exists(select 1 from regexp_matches(regexp_replace(raw, ' WROTE.*$', ''), ids, 'g') m where position(m[1] in ar) = 0)) then 'LISTS' when a ~ (select 'زاهر المستهدف|Zaher Target|\mPBET\M|' || national_id || '|' || iban || '|' || phone from public.employees where emp_no = 'PBET') then 'LISTS' when a ~ '^R:.* WROTE| WROTE' then 'OPEN' when a = 'R:' and b ~ '^(R:$|E:)' then 'empty' when a = b and a ~ '^E:' then 'same error' when a = b then 'same' else 'OPEN' end, case when a ~ 'زاهر|Zaher|PBET' then substr(a, greatest(1, regexp_instr(a, 'زاهر|Zaher|PBET') - 120), 260) else left(a, 300) end, left(b, 200));
      end loop;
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
                   and (f.ar ~ '\mp_(?!company|emp|user|branch|employee|member)[a-z_]+ uuid' or f.ar ~ 'jsonb') order by o limit 5) x union all select null, null loop
        a := pb.norm(pb.call('select ' || case when f.proretset then 'string_agg(to_jsonb(x)::text, '','')' else 'max(to_jsonb(x)::text)' end || format(' from public.%I(', f.proname) || coalesce(pb.args(f.oid, 'own', r.id), '') || ') x'));
        insert into pb.good values (f.proname, w, r.tbl, left(a, 300));
      end loop;
      a := pb.norm(pb.call('select ' || case when f.proretset then 'string_agg(to_jsonb(x)::text, '','')' else 'max(to_jsonb(x)::text)' end || format(' from public.%I(', f.proname) || coalesce(pb.args(f.oid, 'bare', null), '') || ') x'));
      insert into pb.good values (f.proname, w, 'bare', left(a, 300));
    end loop;
  end loop;
end $$;
-- the column that says whose row it is: a person (e), a user (u) or a branch (b). Whoever is only named on it (a driver, a custodian, the one
-- who wrote it) does not make it his
create function pb.pcol(n text) returns text language sql immutable as $$
  select case when n in ('branch_id', 'branch') then 'b' when n in ('employee_id', 'emp', 'emp_id', 'employee', 'holder_emp') then 'e' when n = 'user_id' then 'u' else '' end $$;
-- ===== the tables themselves: every table with an employee, a user or a branch, read and written directly as the app may do =====
create table pb.trow(tbl text, own boolean, rid tid, j jsonb, cols text, child boolean not null default false);
-- p_all: the row names the person in every such column; otherwise one column at a time is not needed: a rule that lets him in by any of them would show it
-- p_child: the second round, the lines of such a row: tables without a column of their own whose foreign key names one
create function pb.tfill(p_own boolean, p_child boolean default false, p_deep boolean default false) returns void language plpgsql as $$
declare e_ text := case when p_own then 'ec' else 'et' end; u_ text := case when p_own then 'uc' else 'ut' end; b_ text := case when p_own then 'bm' else 'bt' end; t text; col record; cols text; vals text; k text; rid tid; j jsonb; allc text;
begin
  set local session_replication_role = replica;
  for t in select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname not in ('employees','members','branches','companies','company_subscriptions')
             and exists(select 1 from pg_attribute a where a.attrelid = c.oid and a.atttypid = 'uuid'::regtype and pb.pcol(a.attname) <> '' and not a.attisdropped) <> p_child and not exists(select 1 from pb.trow d where d.tbl = c.relname and d.own = p_own)
             and (not p_child or exists(select 1 from pg_constraint fk join pb.trow z on z.tbl = fk.confrelid::regclass::text and z.own = p_own and (p_deep or not z.child) and z.j ? 'id' where fk.contype = 'f' and fk.conrelid = c.oid and cardinality(fk.conkey) = 1)) order by 1 loop
      cols := ''; vals := '';
      for col in select a.attname n, format_type(a.atttypid, null) ty, a.attnotnull nn, a.atthasdef or a.attidentity <> '' df, a.attgenerated <> '' gen from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attnum > 0 and not a.attisdropped order by a.attnum loop
        continue when col.gen;
        k := case when col.n = 'company_id' then '(select id from pb.v where k = ''co'')'
          when col.ty = 'uuid' and pb.pcol(col.n) <> '' then format('(select id from pb.v where k = %L)', case pb.pcol(col.n) when 'e' then e_ when 'u' then u_ else b_ end)
          when col.ty = 'uuid' and p_child and exists(select 1 from pg_constraint fk join pb.trow z on z.tbl = fk.confrelid::regclass::text and z.own = p_own and (p_deep or not z.child) and z.j ? 'id' where fk.contype = 'f' and fk.conrelid = ('public.' || t)::regclass and fk.conkey = array[(select a2.attnum from pg_attribute a2 where a2.attrelid = fk.conrelid and a2.attname = col.n)])
            then (select quote_literal(z.j->>'id') || '::uuid' from pg_constraint fk join pb.trow z on z.tbl = fk.confrelid::regclass::text and z.own = p_own and (p_deep or not z.child) and z.j ? 'id' where fk.contype = 'f' and fk.conrelid = ('public.' || t)::regclass and fk.conkey = array[(select a2.attnum from pg_attribute a2 where a2.attrelid = fk.conrelid and a2.attname = col.n)] limit 1)
          when col.ty = 'uuid[]' and col.n ~ 'branch' then format('array[(select id from pb.v where k = %L)]', b_)
          when t = 'crm_leads' and col.n = 'owner_id' then format('(select id from pb.v where k = %L)', u_)   -- the owner of a lead is an account
          when col.nn and not col.df then case when col.ty = 'uuid' then 'gen_random_uuid()' when col.ty in ('text', 'character varying') then '''x'' || gen_random_uuid()::text' when col.ty = 'date' then 'public.riyadh_today()' when col.ty like 'timestamp%' then 'now()'
            when col.ty in ('jsonb', 'json') then '''{}''::jsonb' when col.ty = 'boolean' then 'true' when col.ty like '%[]' then '''{}''' when col.ty like 'time%' then 'time ''08:00''' when col.ty = 'inet' then '''127.0.0.1''::inet' when col.ty = 'bytea' then '''\x00''::bytea' when col.ty ~ '^(integer|bigint)' then '(floor(random() * 1e6) + 1)::int' else '(floor(random() * 8) + 1)::int' end end;
        if k is not null then cols := cols || ',' || quote_ident(col.n); vals := vals || ',' || k; end if;
      end loop;
      select string_agg(quote_ident(a.attname), ',' order by a.attnum) into allc from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attnum > 0 and not a.attisdropped and a.attgenerated = '' and a.attidentity <> 'a';
      begin
        execute format('insert into public.%I(%s) select %s returning ctid, to_jsonb(%I.*)', t, substr(cols, 2), substr(vals, 2), t) into rid, j;
        insert into pb.trow values (t, p_own, rid, j, allc, p_child);
      exception when unique_violation then   -- one of him is there already
        execute format('select ctid, to_jsonb(%I.*) from public.%I where to_jsonb(%I.*)::text ~ $1 limit 1', t, t, t) into rid, j using (select string_agg(v1.id::text, '|') from pb.v v1 where v1.k in (e_, u_, b_)); insert into pb.trow values (t, p_own, rid, j, allc);
      when others then insert into pb.trow values (t, p_own, null, to_jsonb(sqlerrm), null, p_child); end;
  end loop;
end $$;
-- the people's own rows of the two lists of the company
create function pb.tbase() returns void language sql as $$
  insert into pb.trow select 'members', v.k = 'uc', m.ctid, to_jsonb(m.*), (select string_agg(quote_ident(attname), ',' order by attnum) from pg_attribute where attrelid = 'public.members'::regclass and attnum > 0 and not attisdropped and attgenerated = '') from public.members m join pb.v v on v.id = m.user_id and v.k in ('ut', 'uc');
  insert into pb.trow select 'employees', v.k = 'ec', m.ctid, to_jsonb(m.*), (select string_agg(quote_ident(attname), ',' order by attnum) from pg_attribute where attrelid = 'public.employees'::regclass and attnum > 0 and not attisdropped and attgenerated = '') from public.employees m join pb.v v on v.id = m.id and v.k in ('et', 'ec') $$;
-- the rows point at each other: a line of the person's row at that row, a paper at its document (some name it by a kind and a number, without a key)
create function pb.tlink(p_own boolean) returns void language plpgsql as $$
declare r record; k record; rid2 tid; j2 jsonb; m record;
begin
  set local session_replication_role = replica;
  for r in select * from pb.trow where own = p_own and rid is not null loop
    rid2 := r.rid; j2 := r.j;
    for k in select a.attname col, z.j->>'id' id from pg_constraint fk join pg_attribute a on a.attrelid = fk.conrelid and a.attnum = fk.conkey[1] join pb.trow z on z.tbl = fk.confrelid::regclass::text and z.own = p_own and z.j ? 'id' and z.tbl <> r.tbl
              where fk.contype = 'f' and cardinality(fk.conkey) = 1 and fk.conrelid = ('public.' || r.tbl)::regclass and pb.pcol(a.attname) = '' and a.attgenerated = '' and r.j->>a.attname is not null loop
      begin execute format('update public.%I set %I = $1 where ctid = $2 returning ctid, to_jsonb(%I.*)', r.tbl, k.col, r.tbl) into rid2, j2 using k.id::uuid, rid2; exception when others then null; end;
    end loop;
    for m in select * from (values ('credit_notes', 'doc_id', 'sales_invoices', 'kind', 'sales'), ('zatca_docs', 'doc_id', 'sales_invoices', 'kind', 'invoice'), ('credit_overrides', 'doc_id', 'sales_orders', 'doc_kind', 'order'), ('price_overrides', 'doc_id', 'sales_orders', 'doc_kind', 'order'),
        ('qc_inspections', 'ref_id', 'goods_receipts', 'ref_kind', 'receipt'), ('csat_requests', 'ref_id', 'sales_invoices', 'ref_kind', 'invoice'), ('record_notes', 'ref_id', 'employees', 'entity', 'employee'), ('archive_docs', '', '', 'section', 'hr')) x(t, c, p, kc, kv) where x.t = r.tbl loop
      if m.c <> '' then execute format('update public.%I set %I = %L, %I = %L where ctid = $1 returning ctid, to_jsonb(%I.*)', r.tbl, m.c, (select z.j->>'id' from pb.trow z where z.tbl = m.p and z.own = p_own limit 1), m.kc, m.kv, r.tbl) into rid2, j2 using rid2;
      else execute format('update public.%I set %I = %L where ctid = $1 returning ctid, to_jsonb(%I.*)', r.tbl, m.kc, m.kv, r.tbl) into rid2, j2 using rid2; end if;
    end loop;
    if rid2 is distinct from r.rid then update pb.trow set rid = rid2, j = j2 where tbl = r.tbl and own = r.own; end if;
  end loop;
end $$;
create table pb.tout(tbl text, who text, own boolean, seen boolean, upd boolean, del boolean, ins boolean);
create function pb.trun(p_who text[]) returns void language plpgsql as $$
declare r record; w text; s boolean; u boolean; d boolean; i boolean; n int; c text;
begin
  foreach w in array p_who loop
    perform set_config('request.jwt.claim.sub', (select id::text from pb.v where k = w), false);
    for r in select * from pb.trow where rid is not null loop
      s := false; u := false; d := false; i := false;
      select quote_ident(a.attname) into c from pg_attribute a where a.attrelid = ('public.' || r.tbl)::regclass and a.attnum > 0 and not a.attisdropped and a.attgenerated = '' and has_column_privilege('authenticated', a.attrelid, a.attnum, 'update') order by a.attnum desc limit 1;
      begin
        set local session_replication_role = replica; set local role authenticated;
        begin execute format('select count(*) from public.%I where ctid = $1', r.tbl) into n using r.rid; s := n > 0; exception when insufficient_privilege then null; end;
        if c is not null then begin execute format('update public.%I set %s = %s where ctid = $1', r.tbl, c, c) using r.rid; get diagnostics n = row_count; u := n > 0; raise exception using errcode = 'ZZ002'; exception when insufficient_privilege then null; when sqlstate 'ZZ002' then null; end; end if;
        begin execute format('delete from public.%I where ctid = $1', r.tbl) using r.rid; get diagnostics n = row_count; d := n > 0; raise exception using errcode = 'ZZ002'; exception when insufficient_privilege then null; when sqlstate 'ZZ002' then null; end;
        begin execute format('insert into public.%I(%s) select %s from jsonb_populate_record(null::public.%I, $1)', r.tbl, r.cols, r.cols, r.tbl) using r.j || case when jsonb_typeof(r.j->'id') = 'string' then jsonb_build_object('id', gen_random_uuid()) else '{}' end; i := true; raise exception using errcode = 'ZZ002';
          exception when insufficient_privilege then null; when sqlstate 'ZZ002' then null; when unique_violation then i := true; end;
        raise exception using errcode = 'ZZ003', message = concat_ws(',', s, u, d, i);
      exception when sqlstate 'ZZ003' then c := sqlerrm; when others then c := 'false,false,false,false'; insert into pb.tout values (r.tbl || ' ' || sqlerrm, w, r.own, null, null, null, null); end;
      insert into pb.tout values (r.tbl, w, r.own, split_part(c, ',', 1)::boolean, split_part(c, ',', 2)::boolean, split_part(c, ',', 3)::boolean, split_part(c, ',', 4)::boolean);
    end loop;
  end loop;
end $$;
-- a stranger writes them, so a default of auth.uid() names none of the people below
select set_config('request.jwt.claim.sub', gen_random_uuid()::text, false) \g /dev/null
select pb.tfill(false), pb.tfill(true) \g /dev/null
select pb.tfill(false, true), pb.tfill(true, true), pb.tbase() \g /dev/null
select pb.tfill(false, true, true), pb.tfill(true, true, true) \g /dev/null
select pb.tfill(false, true, true), pb.tfill(true, true, true) \g /dev/null
select pb.tlink(false), pb.tlink(true) \g /dev/null
do $$ begin perform pb.trun(array['uh', 'uf', 'um', 'ua', 'ux', 'ug']); end $$;
-- open on purpose, with the reason:
--   who is on a team, and the names a request is routed to: adm_team, gov_team, grc_team, it_team, legal_team, ga_agents, cs_teams, cs_team_members
--   the company's own set-up and calendar: appr_rules, cost_centers, grc_settings, mfg_settings, rooms, room_bookings, work_sites (read), okr_objectives (read)
--   work of the company without a branch, done by its office: crm_activities, project_members, rfq_committee, rfq_tech_scores, policy_draft_votes
--   customers and suppliers, sold to and bought from by every branch, with what belongs to them and not to a paper: contacts, addresses, contracts, points,
--     cards, price agreements, statements, reminders, ratings, their files, their screening; a sales lead is read, and changed by his own colleagues only
--   the structure and the plans of departments (a department may work in several branches), camps and shared housing, the catalogues of service and IT,
--     the settings of the shops and of customer service, conversations and thanks between colleagues, ideas and surveys of the company
--   the owner's own request, which waits for whoever answers it: owner_password_requests.
select t.ok(x.l is null, 'branch rule (0372): someone limited to branches sees and changes no row of another branch, table by table', x.l) from (
  select string_agg(distinct o.tbl || ' (' || o.who || ')', ' ') l from pb.tout o where not o.own and (o.seen or o.upd or o.del or o.ins) and o.who in ('uh', 'uf', 'um', 'ua')
     and o.tbl <> all('{adm_team,gov_team,grc_team,it_team,legal_team,ga_agents,cs_teams,cs_team_members,appr_rules,cost_centers,grc_settings,mfg_settings,rooms,room_bookings,crm_activities,project_members,rfq_committee,rfq_tech_scores,policy_draft_votes,owner_password_requests}'::text[])
     and o.tbl <> all('{agreement_clauses,agreement_comments,agreement_files,agreement_obligations,agreement_renewals,agreement_reviews,agreement_signatures,agreement_slas,agreement_versions,agreements,calibration_sessions,camp_meal_days,camp_meal_plans,camp_routes,chan_exports,chat_channels,chat_posts,company_announcements,cs_categories,cs_contracts,cs_esc_rules,cs_kb_articles,cs_macros,cs_problems,cs_sla_policies,customer_assets,departments,dunning_log,foreign_payroll,gift_card_moves,gift_cards,headcount_plans,housing_inspections,housing_units,it_catalog,item_suppliers,job_descriptions,kudos,loyalty_ledger,mkt_consents,okr_key_results,ot_budgets,parties,party_addresses,party_contacts,party_iban_changes,party_owners,pay_budgets,portal_links,proj_programs,purch_appr_rules,purchase_agreement_lines,purchase_agreements,rd_idea_steps,rd_ideas,rebate_settlements,roster_needs,sales_channels,sales_mails,sanction_decisions,sanction_hits,sanction_state,store_items,store_link_state,store_links,supplier_applications,supplier_ratings,supplier_status_log,survey_actions,tax_assessments,tp_transactions,trade_terms,vendor_stmt_lines,vendor_stmts,visitor_chat_msgs}'::text[])
     and not (o.tbl = 'crm_leads' and not (o.upd or o.del or o.ins))
     and not (o.tbl in ('work_sites', 'okr_objectives') and not (o.upd or o.del or o.ins))) x;
select t.ok(x.l is null, 'branch rule (0372): nor a file behind such a row', x.l) from (
  select string_agg(distinct o.tbl || ' (' || o.who || ')', ' ') l from pb.tout o where not o.own and (o.seen or o.upd or o.del or o.ins) and o.tbl in (select unnest(public.file_tables())) and o.tbl <> all('{agreement_files,supplier_files}'::text[]) and o.who in ('uh', 'uf', 'um', 'ua')) x;
select t.ok(x.l is null, 'branch rule (0372): on the rows of his own branch he does all that his role does without a limit', x.l) from (
  select string_agg(o.tbl || ' (' || o.who || ')', ' ') l from pb.tout o join pb.tout n on n.tbl = o.tbl and n.own and n.who = case o.who when 'uh' then 'ux' else 'ug' end
   where o.own and o.who in ('uh', 'uf') and o.tbl <> all('{corp_card_settlements,journal_line_dims,store_issues,store_issue_lines,store_issue_backs,bank_lines,bank_recons,bank_cleared,acct_engagements,acct_requests,acct_messages,acct_files,acct_log}'::text[])   -- 0272, 0320, 0365, 0380 (the accounting office works on the books of the whole company): of the whole company, or by the branch of the entry and of the order
     and (o.seen, o.upd, o.del, o.ins) is distinct from (n.seen, n.upd, n.del, n.ins)) x;
-- a table the probe could not fill, or one nobody may read directly, is judged by its text
select t.ok(x.l is null, 'branch rule (0372): every table with an employee, a user or a branch has a rule, is closed, or was looked at above', x.l) from (
  select string_agg(r.tbl, ' ') l from (select tbl from pb.trow where not child group by tbl having bool_or(rid is null)) r
   where exists(select 1 from pg_policies z where z.schemaname = 'public' and z.tablename = r.tbl and z.permissive = 'PERMISSIVE') and not exists(select 1 from pg_policies z where z.schemaname = 'public' and z.tablename = r.tbl and coalesce(z.qual, '') ~ 'scoped_') and r.tbl <> all('{grc_settings,mfg_settings,pos_shifts}'::text[])) x;   -- one row a company, or one open shift
select t.ok((select count(distinct tbl) > 240 from pb.tout where not own), 'branch rule (0372): the probe reached the tables', (select count(distinct tbl)::text from pb.tout where not own));
-- ===== the functions, now that every ruled table has a row of the target =====
-- a list answers only for a state it looks for: hours waiting, a candidate in the pool, a bonus due, a fine of the company
do $$ declare r record; begin
  set local session_replication_role = replica;
  for r in select * from (values ('timesheets', $q$status = 'submitted', reviewed_by = null$q$), ('candidates', $q$pool = true, pool_until = public.riyadh_today() + 90, stage = 'hired'$q$),
      ('job_referrals', $q$bonus_status = 'waiting', bonus = 1000, bonus_due_on = public.riyadh_today() - 1$q$), ('fleet_fines', $q$status = 'decided', bearer = 'company', paid_on = null, paid_log = null, loan_request = null$q$),
      ('fleet_accidents', $q$status = 'open', claim_status = 'none', repair_order = null$q$), ('supply_reqs', $q$status = 'submitted'$q$), ('petty_funds', $q$status = 'active'$q$), ('key_register', $q$status = 'available'$q$), ('key_issues', $q$returned_at = null$q$),
      ('vehicles', $q$active = true$q$), ('cheques', $q$status = 'pending'$q$), ('field_jobs', $q$status = 'open'$q$), ('stock_counts', $q$status = 'open'$q$), ('leases', $q$status = 'draft'$q$), ('rfqs', $q$status = 'open'$q$), ('project_claims', $q$status = 'draft'$q$),
      ('sales_invoices', $q$status = 'posted', doc_type = 'invoice', is_opening = false, total = 100, subtotal = 100$q$), ('purchase_bills', $q$status = 'posted', is_opening = false, total = 100, subtotal = 100$q$), ('sales_orders', $q$kind = 'order', status = 'open'$q$), ('purchase_orders', $q$status = 'open'$q$),
      ('requests', $q$kind = 'purchase', status = 'approved', route = '{f}', step = 1$q$), ('goods_receipts', $q$status = 'posted'$q$), ('delivery_notes', $q$status = 'posted'$q$), ('shop_orders', $q$status = 'new'$q$), ('projects', $q$status = 'active'$q$), ('payment_batches', $q$status = 'pending'$q$)) v(t, x) loop
    execute format('update public.%I set %s where company_id = (select id from pb.v where k = ''co'')', r.t, r.x); end loop; end $$;
create temp table pbl as select w.tbl, (w.j->>'id')::uuid id, w.own from pb.trow w where w.rid is not null and w.j->>'id' ~ '^[0-9a-f]{8}-'
   and (exists(select 1 from pg_policies z where z.schemaname = 'public' and z.tablename = w.tbl and z.policyname = 'branch_scope') or w.tbl in (select tbl from pb.rec));
delete from pb.rec z using pbl w where w.tbl = z.tbl and w.own = z.own;   -- the row whose parents are his too
insert into pb.rec select tbl, id, own from pbl;
do $$ declare t text; begin for t in select distinct z.tbl from pb.rec z where z.id is not null and not exists(select 1 from pg_trigger g where g.tgrelid = to_regclass('public.' || z.tbl) and g.tgname = 'zzz_pb') loop
  execute format('create trigger zzz_pb after insert or update or delete on public.%I for each row execute function pb.hit()', t); end loop; end $$;
do $$ begin perform pb.run(); perform pb.run_own(); end $$;
-- open on purpose. Colleagues talk, meet and swap shifts across branches, anyone reports an incident anywhere; choosing a colleague by name;
-- «this number is taken» and «not found» in a file name the number he typed; the frame of a round (its name and settings), not its people;
-- a move the owner scheduled is applied on its day; the service times of all tickets follow the company's setting; salary raises by the matrix
-- and payroll differences (and the check before a payroll is approved, 0375) look only at the people he sees, a round gets only his people added;
-- «may he manage these objectives» is answered with no; an approval he may not take names its number; anybody asks to join a training or leaves it, wherever it is held.
-- a request that is already decided says so to whoever tries to decide it (0373)
select t.ok(x.l is null, 'branch probe (0366): no function answers or changes anything about a person, a user or a record of another branch', x.l) from (
  select string_agg(distinct fn || ' (' || who || ': ' || got || ')', E'\n') l from pb.out where verdict = 'OPEN' and fn <> all('{appt_request,chat_dm,chat_group_new,swap_ask,sec_report,bonus_plan_save,cal_session_create,perf_cycle_progress,job_changes_apply,cs_sla_reapply,merit_apply,payroll_variance,payroll_check,review_cycle_add,okr_can_manage,appr_act_many,train_enroll,train_withdraw,training_company,appt_busy,kudos_send,close_review_cycle,review_cycle_set_name_en,field_job_save,mail_receive,visitor_register,decide_request,request_clarify,request_return}'::text[])) x;
select t.ok(x.l is null, 'branch probe (0366): no list names him, except where colleagues are chosen', x.l) from (
  select string_agg(distinct fn || ' (' || who || ')', ' ') l from pb.out where verdict = 'LISTS' and fn <> all('{chat_people,cs_people,delegation_people,member_names,project_people,tender_people,adm_team_list,member_grants_list,import_contracts,import_documents,import_employees,update_employees,appt_managers,face_mine,kudos_wall,perf_cycle_progress,wps_index,mfg_settings_get,store_links_view}'::text[])) x;
-- a call that stopped at another question before the branch (a made-up word, a number) proves nothing: there the text must ask for the branch
select t.ok(x.l is null, 'branch probe (0366): and where the call could not get that far, the function asks for the branch', x.l) from (
  with g as (select p.proname n, string_agg(regexp_replace(p.prosrc, '--[^\n]*', '', 'g'), ' ') s, string_agg(pg_get_function_identity_arguments(p.oid), ' ') a from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' group by 1),
  sc as (select distinct tablename tn from pg_policies where schemaname = 'public' and qual ~ 'scoped_')
  select string_agg(g.n, ' ' order by g.n) l from g where g.n in (select fn from pb.out where verdict in ('same error', 'same', 'unreached'))
    and g.s !~ 'branch_ok|hr4_emp_ok|scoped_emps|branch_scope|scoped_branch|unscoped_cos|_scope_need|_scope_ok|need_all_branches|scoped_wh|wh_ok|stock_wh_scope|work_people'
    and (g.a ~ '\mp_[a-z_]*(emp|employee|user|branch|manager|driver|assigned|member)[a-z_]* uuid' or g.s ~ '->>\s*''([a-z_]*_)?(emp|employee|employee_id|user|branch|branch_id|driver|to_emp|assigned)'''
      or g.a ~ '\mp_(?!company)[a-z]+ uuid' and exists(select 1 from sc where g.s ~ ('(from|update|into|join)\s+public\.' || sc.tn || '\M')))
    -- asked by a function, a view or a trigger they go through
    and g.n <> all('{adm_sig,booking_save,dir_issue,gate_log_add,key_save,mpass_save,jd_save,oee_save,party_statement,probation_review_save,request_file,fp_reveal,hire_candidate,trial_balance_full,okr_progress,work_task_progress}'::text[])
    -- company-level records (a department has no branch: work_dept_has gives two counts to whoever may delete it), a shop's own till, and those that only name a colleague as responsible, driver, approver or invited
    -- of the whole company (legal, governance, the owner, shared customers), a person's own, or asked by the function behind
    and g.n <> all('{acct_assign,acct_room,ann_ack,appr_act,appt_save,audit_report_issue,auditor_proposals,chan_import,chat_group_set,credit_approve,crm_import,csub_start,dist_plan,gov_indep_save,group_company_create,group_reader_add,group_delegate_add,group_reader_remove,iban_change_decide,it_change_step,it_sam_reclaim,kpi_goal_save,law_firm_assign,legal_access_set,legal_doc_generate,org_plan_archive,org_plan_draft,payroll_adjust,platform_owner_pw_reset,platform_site_request_save,policy_draft_submit,room_opts_set,safety_talk_ack,sales_mail_link,wb_assign,wb_exclude,work_dept_has}'::text[])
    -- internal_apply (0394): an opening offered to every employee of the company; it writes the caller's own application and takes no person and no branch (as careers_apply, referral_submit)
    and g.n <> all('{careers_apply,internal_apply,corr_refer,custom_role_save,delegation_set,event_followup,headcount_decide,it_catalog_order,it_ticket_update,pos_park,project_hours,project_invoice_hours,referral_submit,vehicle_ack,access_note,appr_submit,asset_details,asset_transfer,bom_cost,candidate_score_save,cheque_return,corr_issue,credit_status,cs_esc_save,cs_problem_save,cs_reg_save,cwip_add_cost,delivery_assign,field_job_save,fleet_trip_request,grc_team_set,headcount_submit,housing_insp_start,ic_bill_make,ic_cn_post,issue_save,it_asset_event,it_audit_scan,kudos_send,maint_save,member_live,ms_bill,oee_prefill,oee_report,offer_save,okr_can_manage,party_netting,perf_cycle_setup,permit_save,petty_claim_decide,policy_ack,portal_repair_decide,pos_return,pos_sale,pos_sale_pts,program_save,project_template_apply,prq_convert,prq_save,purch_appr_rule_save,rd_capitalise,rd_idea_move,room_book_x,slot_add,stock_adjust,stock_issue_project,store_link_set,survey_action_save,swot_save,vendor_stmt_create,vendor_stmt_result,workflow_set2}'::text[])) x;
    -- platform_site_request_save (0393): «assigned» is one of Waad's own team, on a request of the website that belongs to no company; platform_need('support') is asked first
    and g.n <> all('{careers_apply,corr_refer,custom_role_save,delegation_set,event_followup,headcount_decide,it_catalog_order,it_ticket_update,pos_park,project_hours,project_invoice_hours,referral_submit,vehicle_ack,access_note,appr_submit,asset_details,asset_transfer,bom_cost,candidate_score_save,cheque_return,corr_issue,credit_status,cs_esc_save,cs_problem_save,cs_reg_save,cwip_add_cost,delivery_assign,field_job_save,fleet_trip_request,grc_team_set,headcount_submit,housing_insp_start,ic_bill_make,ic_cn_post,issue_save,it_asset_event,it_audit_scan,kudos_send,maint_save,member_live,ms_bill,oee_prefill,oee_report,offer_save,okr_can_manage,party_netting,perf_cycle_setup,permit_save,petty_claim_decide,policy_ack,portal_repair_decide,pos_return,pos_sale,pos_sale_pts,program_save,project_template_apply,prq_convert,prq_save,purch_appr_rule_save,rd_capitalise,rd_idea_move,room_book_x,slot_add,stock_adjust,stock_issue_project,store_link_set,survey_action_save,swot_save,vendor_stmt_create,vendor_stmt_result,workflow_set2}'::text[])) x;
-- a call that no longer fits the function behind it (a number where an id is asked) would pass for a refusal
select t.ok(x.l is null, 'branch rule (0373): no question is asked in a way the database does not know', x.l) from (
  select string_agg(distinct fn || ': ' || left(got, 160), E'\n') l from (select fn, got from pb.out union all select fn, got from pb.good) z where got ~ '^E:42(883|703|P01|804|725)') x;
-- the class itself, by the text of every function whatever the calls above met: one that takes a document by its number (as an argument or
-- inside its json) asks for the branch
create view pb.f as select p.proname n, regexp_replace(regexp_replace(p.prosrc, '--[^\n]*', '', 'g'), '\s+', ' ', 'g') s, regexp_replace(p.prosrc, '--[^\n]*', '', 'g') ~ 'branch_ok|hr4_emp_ok|scoped_emps|branch_scope|scoped_branch|unscoped_cos|_scope_need|_scope_ok|need_all_branches|scoped_wh|wh_ok|scoped_docs|stock_wh_scope|jl_rows|cs_can_ticket|cs_rma_mine|rescission_mine|work_people' g
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype and has_function_privilege('authenticated', p.oid, 'execute');
create view pb.ruled as select distinct tablename t from pg_policies where schemaname = 'public' and permissive = 'RESTRICTIVE' and coalesce(qual, '') ~ 'unscoped_cos|scoped_';
-- his own paper (his work log and its marks too, 0385), or a step that names him: decided inside by the maker, the approver, the deputy or the committee (appr_acts_for and can_act_self ask for the branch of a role); a colleague
-- chosen by name; the supplier shared by all; the owner's settings; the central store that feeds every branch
-- internal_apply, internal_withdraw (0394): his own application only (internal_emp = the caller), to an opening offered to every employee of the company
select t.ok(x.l is null, 'branch rule (0373): every function that takes a document by its number asks for the branch', x.l) from (
  select string_agg(distinct f.n, ' ') l from pb.f, regexp_matches(f.s, 'public\.([a-z_0-9]+)(?: [a-z_]{1,4})?(?: set (?:(?!;| from public| where ).)*)? where (?:[a-z_]+\.)?id = (p_[a-z_]+)', 'g') m join pb.ruled on ruled.t = m[1]
   where not f.g and f.n <> all('{cs_reg_reply,my_task_report,appr_act,appr_act_solo,appr_cancel,appr_execute,pos_appr_complete,pos_appr_status,decide_request,request_clarify,request_return,trip_option_add,tender_score,vehicle_ack,trip_stop_done,swap_ask,train_enroll,train_withdraw,training_company,appt_request,assistant_set,careers_apply,internal_apply,internal_withdraw,kudos_send,member_live,policy_exception_request,probation_review_save,proj_mgr,referral_submit,request_file,fp_reveal,iban_change_request,ticket_status,face_photo_lift,gov_exec_set,grc_sensitive_set,group_fa_link,dist_plan,jd_budget,je_visible,okr_progress,sales_mail_link,work_log_delete,work_log_reply}'::text[])) x;
-- new papers (the branch of the maker), a colleague named as responsible, a public page or a link, and the set-up of a department
select t.ok(x.l is null, 'branch rule (0373): or finds it inside what it is sent', x.l) from (
  select string_agg(distinct f.n, ' ') l from pb.f where not f.g and f.s ~ '->>''[a-z_]+''(, *'''')?\)*::uuid' and exists(select 1 from pb.ruled where f.s ~ ('public\.' || ruled.t || '\M')) and f.n <> all('{appr_submit,audit_req_save,booking_save,branch_save,camp_meal_save,content_save,corr_refer,cs_esc_save,cs_problem_save,dir_issue,event_save,face_reviewers_set,field_op,gate_log_add,hr_link_act,lead_form_save,legal_hold_issue,mtg_save,org_plan_apply,org_plan_save,pos_sale_pts,post_purchase_bill,post_sales_invoice,post_sales_invoice_sn,post_sales_invoice_tax,prepay_invoice_post,program_save,purch_plan_save,qms_review_approve,rd_idea_move,request_file,sec_report,shop_order,supplier_portal_act,supply_req_submit,survey_action_save,swot_save,tender_score,timesheet_submit,consent_set,crm_pipeline_save,work_log_save}'::text[])) x;
select t.ok(x.l is null, 'branch rule (0373): or takes several at once', x.l) from (   -- the owner's own settings, a draft plan, an employee's own signature
  select string_agg(distinct f.n, ' ') l from pb.f, regexp_matches(f.s, 'public\.([a-z_0-9]+)(?: [a-z_]{1,4})?(?: set (?:(?!;| from public| where ).)*)? where [^;]{0,80}?\mid = any\(', 'g') m join pb.ruled on ruled.t = m[1]
   where not f.g and f.n <> all('{exec_members_set,org_plan_save,policy_ack,work_replies_seen}'::text[])) x;
-- periods, closing, the chart of accounts, the bank and the settings belong to the whole company
-- not these: a document that opens the account it needs or releases its own bank line, a person's own notifications, the platform's settings
select t.ok(x.l is null, 'branch rule (0373): the books and the settings of the company are changed by who sees every branch', x.l) from (
  select string_agg(distinct f.n, ' ') l from pb.f, regexp_matches(f.s, '(?:insert into|update|delete from) public\.([a-z_0-9]+)', 'g') m
   where m[1] ~ '(_settings|_locks|_closings)$|^(accounts|bank_lines|bank_recons|opening_batches|budget_rounds|budget_scenarios|budget_scenario_lines|fx_acct_revals|fx_revaluations|fx_runs|vat_returns|acct_recons|acct_unlocks|close_tasks|close_task_marks|dim_budgets|fin_segments)$'
     and f.s !~ 'need_all_branches|all_scope_need' and f.n <> all('{cs_rma_part,cs_rma_replace,gift_card_issue,gov_fee_post,maint_part_issue,petty_open,pos_shift_close,project_equipment_post,stock_issue_project,supply_req_decide,ticket_pay,ticket_prov_post,sandbox_create,payment_void,reverse_journal,notif_prefs_set,platform_card_settings_set,platform_invoice_settings_set,platform_lawfirm_captcha_set,platform_renewal_settings_set,platform_set_settings,platform_tr_limit_set}'::text[])) x;
-- the other half: with a colleague, a record and the branch of his own, or with nothing chosen (as a screen opens), nothing is refused for the
-- branch. Whole-company figures (need_all_branches) and the whole payroll are the exceptions; the rest ask him to name a branch of his.
-- (a line of a bill, an instalment or a work session by its number, which is of the other branch here; demand by season is of the whole company; for a request he names his store)
select t.ok(x.l is null, 'branch probe (0366): on his own branch nobody is told that it is not his', x.l) from (
  select string_agg(distinct g.fn || ' (' || g.who || ': ' || left(g.got, 120) || ')', E'\n') l from pb.good g where g.got ~ 'خارج فروعك|خارج الفروع|على مستوى المنشأة كلها|من فروعك|ليس في فروعك'
     and not exists(select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = g.fn and p.prosrc ~ 'need_all_branches\(')
     and g.fn <> all('{deferred_tax_calc,fx_acct_post,tax_dep_to_book,vat_apport_year_post,payroll_prepare,hse_save,ga_viol_save,member_branches_set,asset_from_bill_line,loan_pay,floor_pause,floor_stop,season_apply,supply_req_decide}'::text[])) x;
select t.ok((select count(distinct fn) > 400 from pb.good where who = 'uh' and got like 'R:%') and (select count(distinct fn) > 400 from pb.good where who = 'uf' and got like 'R:%'), 'branch probe (0366): and most functions do answer him',
  (select string_agg(who || ' ' || n, ', ') from (select who, count(distinct fn) n from pb.good where got like 'R:%' group by 1) z));
select format('%s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) as summary from t.results \gset
\warn :summary
