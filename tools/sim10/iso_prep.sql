-- Only on a throwaway copy of the snapshot: every table gets rows of every company, every free text carries «§company:table§», and a write that touches another
-- company's row says so. The checks on columns are dropped because the made-up rows need not satisfy them.
\set ON_ERROR_STOP 1
set client_min_messages = error;
drop schema if exists iso cascade; create schema iso;
create table iso.co as select k, id, brand, coalesce(cfg->>'group_of', k) grp from s10.co;
do $$ declare r record; begin for r in select conrelid::regclass t, conname from pg_constraint where contype = 'c' and connamespace = 'public'::regnamespace and conrelid <> 0 and pg_get_constraintdef(oid) !~ 'ANY' loop execute format('alter table %s drop constraint %I', r.t, r.conname); end loop; end $$;
create table iso.enumcol as select c.conrelid::regclass::text t, a.attname::text c, (regexp_match(pg_get_constraintdef(c.oid), a.attname || '\)? (?:= ANY|<@) \(*ARRAY\[''([^'']+)'''))[1] v from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any(c.conkey) where c.contype = 'c' and c.connamespace = 'public'::regnamespace and pg_get_constraintdef(c.oid) ~ 'ANY|<@';
create table iso.rec(tbl text, k text, id uuid); create index on iso.rec(tbl, k);
create table iso.err(tbl text, k text, e text);
create function iso.freecol(p_t text, p_c text) returns boolean language sql stable as $$ select p_c ~ '(name|title|body|note|desc|reason|text|address|memo|subject|comment|message|detail|remark|about|summary|label|place|location|content|answer|question|goal|outcome|opinion|prospect|counterparty|contact|lesson|finding)' and p_c !~ '(_at|_by|_id|_on|lang|kind|hash|token|key|email|phone|status)$' and not exists(select 1 from iso.enumcol e where e.t = p_t and e.c = p_c) $$;
create function iso.fill(p_k text) returns void language plpgsql as $$
#variable_conflict use_variable
declare cid uuid := (select z.id from iso.co z where z.k = p_k); t text; col record; cols text; vals text; v text; idv uuid; has boolean; hasid boolean; par boolean; n int := 0;
begin
  set local session_replication_role = replica;
  for t in select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname !~ '^(platform_|site_|companies$|company_subscriptions$|members$|group_delegates$|law_firm|visitor_)' and exists(select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'company_id' and not a.attisdropped) order by 1 loop
    hasid := exists(select 1 from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attname = 'id' and a.atttypid = 'uuid'::regtype);
    execute format('select exists(select 1 from public.%I where company_id = $1)', t) into has using cid;
    if not has then
      cols := ''; vals := ''; idv := gen_random_uuid();
      for col in select a.attname::text n, format_type(a.atttypid, null) ty, a.attnotnull nn, a.atthasdef or a.attidentity <> '' df, a.attgenerated <> '' gen, a.attnum num from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attnum > 0 and not a.attisdropped order by a.attnum loop
        continue when col.gen;
        v := case when col.n = 'id' and col.ty = 'uuid' then quote_literal(idv) || '::uuid' when col.n = 'company_id' then quote_literal(cid) || '::uuid'
          when col.ty = 'uuid' then coalesce((select quote_literal(z.id) || '::uuid' from pg_constraint fk join pg_class ft on ft.oid = fk.confrelid join iso.rec z on z.tbl = ft.relname and z.k = p_k where fk.contype = 'f' and fk.conrelid = ('public.' || t)::regclass and fk.conkey = array[col.num] limit 1),
               case when col.n ~ '(emp|employee|driver|holder|manager|assignee)' then quote_literal(s10.e(p_k, 9)) || '::uuid' when col.n ~ '(user|_by$|owner|requester)' then quote_literal(s10.u(p_k, 2)) || '::uuid' when col.nn and not col.df then 'gen_random_uuid()' end)
          when col.ty in ('text', 'character varying') then case when iso.freecol(t, col.n) then quote_literal('§' || p_k || ':' || t || '§ ' || col.n) when col.nn and not col.df then coalesce((select quote_literal(e.v) from iso.enumcol e where e.t = t and e.c = col.n and e.v is not null limit 1), quote_literal(p_k || left(md5(t || col.n || p_k), 8))) end
          when col.nn and not col.df then case when col.ty = 'date' then 'public.riyadh_today()' when col.ty like 'timestamp%' then 'now()' when col.ty in ('jsonb', 'json') then '''{}''::jsonb' when col.ty = 'boolean' then 'true' when col.ty like '%[]' then '''{}''' when col.ty like 'time%' then 'time ''08:00''' when col.ty = 'inet' then '''127.0.0.1''::inet' when col.ty = 'bytea' then '''\x00''::bytea'
            when col.n = 'year' then extract(year from public.riyadh_today())::text when col.n = 'month' then extract(month from public.riyadh_today())::text else (1 + (select count(*) from iso.co z where z.k < p_k))::text end end;
        if v is not null then cols := cols || ',' || quote_ident(col.n); vals := vals || ',' || v; end if;
      end loop;
      begin execute format('insert into public.%I(%s) select %s', t, substr(cols, 2), substr(vals, 2)); exception when others then insert into iso.err values (t, p_k, left(sqlerrm, 160)); continue; end;
    end if;
    if hasid and not exists(select 1 from iso.rec z where z.tbl = t and z.k = p_k) then execute format('insert into iso.rec select %L, %L, id from public.%I where company_id = $1 order by id limit 3', t, p_k, t) using cid; end if;
  end loop;
end $$;
create function iso.mark() returns void language plpgsql as $$
declare r record;
begin
  set local session_replication_role = replica;
  for r in select c.relname t, string_agg(format('%I = left(x.%I, 3000) || %L || z.k || %L', a.attname, a.attname, ' §', ':' || c.relname || '§'), ', ') s from pg_class c join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped and a.atttypid = 'text'::regtype
     where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and iso.freecol(c.relname, a.attname) and a.attgenerated = '' and c.relname !~ '^(platform_|site_|law_firm|companies$|audit_log$)' and exists(select 1 from pg_attribute b where b.attrelid = c.oid and b.attname = 'company_id' and not b.attisdropped) group by 1 loop
    begin execute format('update public.%I x set %s from iso.co z where z.id = x.company_id and x::text !~ %L', r.t, r.s, '§' ); exception when others then insert into iso.err values (r.t, 'mark', left(sqlerrm, 160)); end;
  end loop;
end $$;
select iso.fill(k) from iso.co; select iso.fill(k) from iso.co; select iso.mark();
delete from public.field_privacy; delete from public.module_locks; delete from public.member_grants;   -- nothing hidden by the companies themselves: the widest view
-- whose record is it: every uuid key of every table with a company, and of the lines under them
create table iso.own(id uuid, k text, tbl text);
do $$ declare r record; begin
  for r in select c.relname t from pg_class c join pg_attribute a on a.attrelid = c.oid and a.attname = 'id' and a.atttypid = 'uuid'::regtype join pg_attribute b on b.attrelid = c.oid and b.attname = 'company_id' and not b.attisdropped where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname not in ('attendance') loop
    execute format('insert into iso.own select x.id, z.k, %L from public.%I x join iso.co z on z.id = x.company_id', r.t, r.t); end loop;
  insert into iso.own select id, k, 'companies' from iso.co; insert into iso.own select m.user_id, z.k, 'members' from public.members m join iso.co z on z.id = m.company_id where m.role <> 'owner'; end $$;
create function iso.hit() returns trigger language plpgsql security definer set search_path = iso, public as $$
declare a uuid; b uuid; m text := coalesce(current_setting('s10.mine', true), ''); begin
  if m = '' then return null; end if;
  if tg_op <> 'INSERT' then a := (to_jsonb(old)->>'company_id')::uuid; end if; if tg_op <> 'DELETE' then b := (to_jsonb(new)->>'company_id')::uuid; end if;
  if (a is not null and position(a::text in m) = 0) or (b is not null and position(b::text in m) = 0) then raise warning 'S10HIT % % %', tg_table_name, tg_op, coalesce(a, b); end if; return null; end $$;
do $$ declare t text; begin for t in select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and exists(select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'company_id' and a.atttypid = 'uuid'::regtype and not a.attisdropped) loop execute format('create trigger zzz_iso after insert or update or delete on public.%I for each row execute function iso.hit()', t); end loop; end $$;
grant usage on schema iso to public; analyze;
select 'tables that could not be filled: ' || count(distinct tbl) || coalesce(' ' || left(string_agg(distinct tbl || ' (' || e || ')', '; '), 1500), '') from iso.err;
select 'marked rows of ' || count(distinct tbl) || ' tables, keys ' || count(*) from iso.own;
