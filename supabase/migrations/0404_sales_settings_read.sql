-- 0404: the sales settings (food-cost target, the customer display's line, how long a parked sale is listed) are read by those with the sales
-- permission, like the point of sale's buttons beside them (0329), and no longer by every member (owner's decision, 2026-12-28).
alter policy salesx_settings_r on public.salesx_settings using (company_id in (select public.perm_cos('sales')));
create or replace function public.salesx_get(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(p_company in (select public.perm_cos('sales')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return to_jsonb(public.salesx_cfg(p_company)) - 'updated_by';
end $$;
revoke all on function public.salesx_get(uuid) from public, anon;
grant execute on function public.salesx_get(uuid) to authenticated;
