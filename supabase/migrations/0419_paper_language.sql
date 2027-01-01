-- 0419: Waad's papers in Arabic, in English or in both (the owner, 2 January 2027): the company's English name stands beside the Arabic one.
-- An invoice is never in English alone: a tax invoice, a simplified one and their notes are issued in Arabic, another language only beside it
-- (ZATCA, e-invoicing detailed guideline and FAQ 56, on article 53 of the VAT implementing regulations).
alter table public.platform_settings add column if not exists inv_name_en text check (inv_name_en is null or length(inv_name_en) <= 120);
create or replace function public.platform_invoice_settings() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin perform public.platform_guard();
  return (select jsonb_build_object('inv_name', inv_name, 'inv_name_en', inv_name_en, 'inv_vat', inv_vat, 'inv_cr', inv_cr, 'inv_address', inv_address, 'inv_vat_rate', inv_vat_rate) from public.platform_settings where id); end $$;
do $$ declare x text[]; d text; begin
  foreach x slice 1 in array array[
    ['public.platform_invoice_settings_set(jsonb)', 'update public.platform_settings set inv_name = nullif(btrim(p->>''inv_name''), ''''),', 'update public.platform_settings set inv_name = nullif(btrim(p->>''inv_name''), ''''), inv_name_en = case when p ? ''inv_name_en'' then nullif(btrim(p->>''inv_name_en''), '''') else inv_name_en end,'],
    ['public.inv_snapshot(uuid, text)', '''seller'', jsonb_build_object(', '''seller'', jsonb_build_object(''name_en'', s.inv_name_en, ']] loop
    d := pg_get_functiondef(x[1]::regprocedure);
    if position(x[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, x[2], ''))) / length(x[2]) <> 1 then raise exception '0419: % is not as expected', x[1]; end if;
    execute replace(d, x[2], x[3]);
  end loop; end $$;
notify pgrst, 'reload schema';
