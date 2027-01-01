-- 0418: the agreed price of a quotation is written by the month, as the plans are: once for the year = ten months, by instalments = twelve,
-- so the sheet can show the customer how the year was worked out (the owner, 2 January 2027)
drop function if exists public.platform_quote_price(uuid, integer, text, numeric, numeric);
create or replace function public.platform_quote_price(p_plan uuid, p_employees integer, p_bill text, p_discount numeric default 0, p_year numeric default null, p_month numeric default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare pl public.platform_plans; m numeric; y numeric; s jsonb;
begin
  perform public.platform_quote_need();
  select * into pl from public.platform_plans where id = p_plan and active and not coalesce(legacy, false);
  if pl.id is null then raise exception 'اختر الباقة'; end if;
  if coalesce(p_employees, 0) < 1 or p_employees > 100000 then raise exception 'اكتب عدد الموظفين'; end if;
  if pl.max_employees is not null and p_employees > pl.max_employees then raise exception 'عدد الموظفين (%) أكثر من حد الباقة (%)', p_employees, pl.max_employees; end if;
  if p_bill is null or p_bill not in ('y', 'm') then raise exception 'اختر طريقة الدفع'; end if;
  pl := public.plan_month(pl); m := round(public.plan_quote(pl.price, pl.included_employees, pl.extra_price, p_employees), 2);
  if p_year is not null or p_month is not null then
    if not public.platform_is_super() then raise exception 'السعر الخاص يعتمده مالك منصة وعد' using errcode = '42501'; end if;
    if coalesce(p_month, p_year) <= 0 or coalesce(p_month, p_year) > 100000000 then raise exception 'اكتب السعر المتفق عليه'; end if;
  end if;
  if p_month is not null then m := round(p_month, 2); y := round(m * case when p_bill = 'y' then 10 else 12 end, 2);
  elsif p_year is not null then y := round(p_year, 2); m := round(y / 12, 2);
  else
    if coalesce(m, 0) <= 0 then raise exception 'هذه الباقة بعرض سعر: اكتب السعر الشهري المتفق عليه'; end if;
    y := round(m * case when p_bill = 'y' then 10 else 12 end, 2);
  end if;
  if coalesce(p_discount, 0) < 0 or coalesce(p_discount, 0) >= y then raise exception 'الخصم أقل من السعر'; end if;
  s := public.inv_snapshot(null, null);
  return jsonb_build_object('plan', pl.name, 'month', m, 'year', y, 'discount', coalesce(p_discount, 0), 'total', y - coalesce(p_discount, 0), 'rate', (s->>'rate')::numeric, 'seller', s->'seller', 'included', pl.included_employees, 'extra', pl.extra_price, 'modules', to_jsonb(pl.modules));
end $$;
revoke all on function public.platform_quote_price(uuid, integer, text, numeric, numeric, numeric) from public, anon;
grant execute on function public.platform_quote_price(uuid, integer, text, numeric, numeric, numeric) to authenticated;
do $$ declare d text := pg_get_functiondef('public.platform_quote_send(jsonb)'::regprocedure); a text := 'nullif(p->>''year'', '''')::numeric)'; b text := 'nullif(p->>''year'', '''')::numeric, nullif(p->>''month'', '''')::numeric)'; begin
  if position(b in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0418: platform_quote_send is not as expected'; end if;
  execute replace(d, a, b); end $$;
notify pgrst, 'reload schema';
