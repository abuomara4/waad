-- For the timing sweep on untouched data: only the lists iso.js needs, no filling, no marks, no triggers.
set client_min_messages = error; drop schema if exists iso cascade; create schema iso;
create table iso.co as select k, id, brand, coalesce(cfg->>'group_of', k) grp from s10.co;
create table iso.rec(tbl text, k text, id uuid); create table iso.own(id uuid, k text, tbl text);
do $$ declare r record; begin for r in select c.relname t from pg_class c join pg_attribute a on a.attrelid = c.oid and a.attname = 'id' and a.atttypid = 'uuid'::regtype join pg_attribute b on b.attrelid = c.oid and b.attname = 'company_id' and not b.attisdropped where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' loop
  execute format('insert into iso.rec select %L, z.k, x.id from iso.co z cross join lateral (select id from public.%I where company_id = z.id order by id limit 1) x', r.t, r.t); end loop; end $$;
