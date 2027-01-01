-- 0406: on the first day of a year every company's day, month, quarter, half and year reports fall due together. One run of the e-mail job takes 500, and
-- the copies a person asked for stood last: they waited behind all the others, and a trial copy older than a day is dropped. What a person asked for goes first.
do $$
declare d text := pg_get_functiondef('public.reports_due()'::regprocedure); a text := E'\n  limit 500\n'; b text := E'\n  order by 1 nulls last limit 500\n';
begin
  if position(b in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0406: reports_due is not as expected'; end if;
  execute replace(d, a, b);
end $$;
