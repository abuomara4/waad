-- 0405: the morning rush at the check-in.
-- 1) One check-in asks the shift and sign-in helpers about twenty times, and a function written in plain SQL is planned again at every call: most of the
-- time of a check-in was planning. The same queries, word for word, inside PL/pgSQL keep their plan for the life of the connection. Nothing else
-- changes: the same text, arguments, answer, rights and settings.
do $$
declare f regprocedure; p pg_proc; body text; res text; v text;
begin
  foreach f in array array['public.member_live(uuid, text)', 'public.mfa_required_me()', 'public.domain_block_me()', 'public.aal_ok()', 'public.aal_ok_in(uuid)',
    'public.my_employee(uuid)', 'public.shift_spans(uuid[], date, date)', 'public.shift_span(uuid, date)', 'public.att_bounds(uuid[], date, date)',
    'public.punch_day(uuid, timestamptz)', 'public.my_companies()']::regprocedure[] loop
    select * into p from pg_proc where oid = f;
    if (select lanname from pg_language where oid = p.prolang) <> 'sql' then continue; end if;
    if p.prosrc is null or p.provolatile <> 's' or not p.prosecdef or p.proconfig <> array['search_path=public'] then raise exception '0405: % is not as expected', f; end if;
    res := pg_get_function_result(f);
    body := regexp_replace(p.prosrc, ';\s*$', '');
    v := case when p.proretset then E'\n#variable_conflict use_column\nbegin\n  return query ' || body || E'\n  ;\nend ' else E'\n#variable_conflict use_column\nbegin\n  return (' || body || E'\n  );\nend ' end;
    execute format('create or replace function %s.%I(%s) returns %s language plpgsql stable security definer set search_path = public as %L', 'public', p.proname, pg_get_function_arguments(f), res, v);
  end loop;
end $$;
-- The shift of a person or two over a few days (a check-in) keeps one plan; a report over the whole staff is planned for its size as before. The query
-- itself is copied from shift_spans by this migration, so the two always start the same: a later change to one is a change to both (the test compares them).
do $$
declare s text := (select prosrc from pg_proc where oid = 'public.shift_spans(uuid[], date, date)'::regprocedure); args text := pg_get_function_arguments('public.shift_spans(uuid[], date, date)'::regprocedure);
  res text := pg_get_function_result('public.shift_spans(uuid[], date, date)'::regprocedure); a text := E'\nbegin\n  return query ';
begin
  if position('shift_spans_few' in s) > 0 then return; end if;
  if (length(s) - length(replace(s, a, ''))) / length(a) <> 1 then raise exception '0405: shift_spans is not as expected'; end if;
  execute format('create or replace function public.shift_spans_few(%s) returns %s language plpgsql stable security definer set search_path = public set plan_cache_mode = force_generic_plan as %L', args, res, s);
  execute format('create or replace function public.shift_spans(%s) returns %s language plpgsql stable security definer set search_path = public as %L', args, res,
    replace(s, a, E'\nbegin\n  if cardinality(p_emps) <= 3 and p_to - p_from <= 7 then return query select * from public.shift_spans_few(p_emps, p_from, p_to); return; end if;\n  return query '));
end $$;
revoke all on function public.shift_spans_few(uuid[], date, date) from public, anon, authenticated;
-- 2) Two taps of one person at the same instant: one record is kept, and the other tap now reads «you checked in a moment ago» instead of a general message.
do $$
declare d text := pg_get_functiondef('public.clock(uuid, numeric, numeric, numeric, text, text)'::regprocedure);
  a text := 'case when e.att_selfie then p_photo end) returning id into rid;';
  b text := 'case when e.att_selfie then p_photo end) on conflict (employee_id, day) do nothing returning id into rid;
  if rid is null then raise exception ''سجّلت حضورك قبل لحظات''; end if;';
begin
  if position('on conflict (employee_id, day) do nothing returning id into rid' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0405: clock is not as expected'; end if;
  execute replace(d, a, b);
end $$;
