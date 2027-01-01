-- 0415: the website's request form takes the numbers people really have. Kept: a Saudi mobile as 05XXXXXXXX (as before), a Saudi landline as 01XXXXXXXX,
-- a unified 9200XXXXX or 800XXXXXXX, and any other country as +country number. A name or a company of digits only is refused.
alter table public.site_requests drop constraint if exists site_requests_phone_check;
alter table public.site_requests add constraint site_requests_phone_check check (phone ~ '^(05[0-9]{8}|01[1-9][0-9]{7}|9200[0-9]{5}|800[0-9]{7}|\+[1-9][0-9]{7,14})$');
create or replace function public.site_phone(p text) returns text language sql immutable set search_path = public as $$
  -- phone_clean: digits, a leading + kept, 00 read as +. +966 or 966 before a Saudi number becomes 0
  select case when s ~ '^5[0-9]{8}$' then '0' || s when s ~ '^0(9200[0-9]{5}|800[0-9]{7})$' then substr(s, 2) else s end
    from (select regexp_replace(regexp_replace(public.phone_clean(p), '^\+?966(?=0?[1-9])', '0'), '^00', '0') s) x
$$;
revoke all on function public.site_phone(text) from public, anon, authenticated;
do $$
declare d text := pg_get_functiondef('public.site_request(jsonb)'::regprocedure);
  a text := 'ph := regexp_replace(regexp_replace(coalesce(public.phone_clean(p->>''phone''), ''''), ''[^0-9]'', '''', ''g''), ''^(00)?966'', '''');';
  b text := 'ph := ''0'' || regexp_replace(ph, ''^0+'', '''');';
  c text := 'if ph !~ ''^05[0-9]{8}$'' then raise exception ''رقم الجوال بصيغة 05XXXXXXXX''; end if;';
  n text := 'if length(nm) < 3 or length(nm) > 120 then'; k text := 'if length(co) < 2 or length(co) > 200 then'; x text;
begin
  if position('site_phone' in d) > 0 then return; end if;
  foreach x in array array[a, b, c, n, k] loop
    if (length(d) - length(replace(d, x, ''))) / length(x) <> 1 then raise exception '0415: site_request is not as expected'; end if; end loop;
  d := replace(d, a, 'ph := public.site_phone(p->>''phone'');'); d := replace(d, b, '');
  d := replace(d, c, 'if coalesce(ph, '''') !~ ''^(05[0-9]{8}|01[1-9][0-9]{7}|9200[0-9]{5}|800[0-9]{7}|\+(?!966)[1-9][0-9]{7,14})$'' then raise exception ''رقم الجوال غير صحيح''; end if;');
  d := replace(d, n, 'if length(nm) < 3 or length(nm) > 120 or public.lat_digits(nm) !~ ''[^0-9[:space:][:punct:]]'' then');
  d := replace(d, k, 'if length(co) < 2 or length(co) > 200 or public.lat_digits(co) !~ ''[^0-9[:space:][:punct:]]'' then');
  execute d;
end $$;
