-- 0381: the limit for correcting a filed VAT return in the next one is SAR 15,000, not 5,000.
--   VAT Implementing Regulations Art. 63(3) as amended, Umm Al-Qura 5 Dhu al-Hijjah 1444 (23 June 2023): https://www.uqn.gov.sa/details?p=23146
--   Below the limit: in the next return. From the limit: the return of its own period is corrected with the Authority.
create or replace function public.zz_p381(p_fn text, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare o oid; d text; n int := 0;
begin
  for o in select p.oid from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'public' and p.proname = p_fn loop
    d := pg_get_functiondef(o);
    if strpos(d, p_old) > 0 then execute replace(d, p_old, p_new); n := n + 1; end if;
  end loop;
  if n <> 1 then raise exception '0381: % found % times', p_fn, n; end if;
end $$;
select public.zz_p381('vat_return_core', 'if abs(corr) > 5000 then', 'if abs(corr) >= 15000 then'),
  public.zz_p381('vat_filed_guard', 'أقل من 5,000 ريال', 'أقل من 15,000 ريال');
drop function public.zz_p381(text, text, text);
