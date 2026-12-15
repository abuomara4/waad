-- 0266: full review, low findings (Labor Law boundary).
-- End of service on resignation, Labor Law Art. 85 (site/kb/labor_law.json, official consolidated text on hrsd.gov.sa):
--   «إذا كان انتهاء علاقة العمل بسبب استقالة العامل يستحق في هذه الحالة ثلث المكافأة بعد خدمة لا تقل مدتها عن سنتين متتاليتين،
--    ولا تزيد على خمس سنوات، ويستحق ثلثيها إذا زادت مدة خدمته على خمس سنوات متتالية ولم تبلغ عشر سنوات، ويستحق المكافأة كاملة
--    إذا بلغت مدة خدمته عشر سنوات فأكثر.»
-- So: under two years = nothing; two to five years INCLUSIVE = one third; more than five and under ten = two thirds; ten or more = full.
-- 0008 gave two thirds at exactly five years (p_years < 5). Only that boundary changes here; how years are counted
-- ((days + 1) / 365 in eos_calc / eos_for_employee) is untouched (pending owner decision on Art. 10, the Hijri year).
-- eos_calc (0002) and eos_for_employee (0261) both read eos_fraction, so they follow.
create or replace function public.eos_fraction(p_reason text, p_years numeric) returns numeric language sql immutable as $$
  select case
    when p_reason in ('art80', 'probation') then 0
    when p_reason = 'resign' then case when p_years < 2 then 0 when p_years <= 5 then 1.0/3 when p_years < 10 then 2.0/3 else 1 end
    when p_reason in ('agree','expiry','employer','noreason','art81','resignw','resignfm','force','ret','disab','death') then 1
    else null end
$$;
