-- 0299: official figures as defaults, each with its source (owner's decision 2026-12-19). A value a company already entered is never
-- overwritten: only empty settings and figures still at the old default are filled. Same figures in app/src/hrcalc.js (tests app/tests/hrcalc_test.js).

-- ================= 1. Nitaqat: the official rule in force, chosen by date =================
-- Ministerial decision 61706 (19 Nov 2020), in force until 24 Apr 2027: Saudi wage ≥ 4,000 = 1, 3,000 to < 4,000 = ½, below = 0;
--   part-time ½ (wage ≥ 3,000); flexible work ⅓.
-- Ministerial decision 88444 (14/05/1448 H = 25 Oct 2026): from 25 Apr 2027 ≥ 5,000 = 1, 4,000 to < 5,000 = ½, below 4,000 = 0; part-time ½ at
--   ≥ 4,000; flexible 1 (160 hours and ≥ 5,000); disabled 4 at ≥ 5,000. From 25 Apr 2028 the same with 6,000 / 5,000.
--   https://www.hrsd.gov.sa/knowledge-centre/decisions-and-regulations/ministerial-decisions/778074
--   https://www.hrsd.gov.sa/sites/default/files/2026-12/88444---qrar-wzary--1-.pdf
-- Ministerial decision 1407 (12/04/1436 H): the 26-week moving average. https://www.hrsd.gov.sa/sites/default/files/2023-02/1407.pdf
-- Not modelled (the company can still enter its own weights): the caps of 88444 (disabled and released prisoners ≤ 10% / 15% of Saudis,
-- co-op students ≤ 4%), released prisoners and strategic-partnership trainees, and the 160 hours of flexible work (Waad keeps no hours there).
-- Below a category's wage floor the worker counts by the ordinary wage rule.
create or replace function public.hr4_nit_phases() returns jsonb language sql immutable set search_path = public as $$
  select '[
    {"from": null, "to": "2027-04-24", "ref": "61706", "full": 4000, "half": 3000, "half_w": 0.5, "weeks": 26,
     "w": {"part_time": 0.5, "flexible": 0.333}, "w_min": {"part_time": 3000},
     "url": "https://www.hrsd.gov.sa/knowledge-centre/decisions-and-regulations/ministerial-decisions/778074"},
    {"from": "2027-04-25", "to": "2028-04-24", "ref": "88444", "full": 5000, "half": 4000, "half_w": 0.5, "weeks": 26,
     "w": {"part_time": 0.5, "flexible": 1, "disabled": 4}, "w_min": {"part_time": 4000, "flexible": 5000, "disabled": 5000},
     "url": "https://www.hrsd.gov.sa/knowledge-centre/decisions-and-regulations/ministerial-decisions/778074"},
    {"from": "2028-04-25", "to": null, "ref": "88444", "full": 6000, "half": 5000, "half_w": 0.5, "weeks": 26,
     "w": {"part_time": 0.5, "flexible": 1, "disabled": 4}, "w_min": {"part_time": 5000, "flexible": 6000, "disabled": 6000},
     "url": "https://www.hrsd.gov.sa/knowledge-centre/decisions-and-regulations/ministerial-decisions/778074"}]'::jsonb
$$;
-- the official phase in force on a day
create or replace function public.hr4_nit_official(p_day date) returns jsonb language sql immutable set search_path = public as $$
  select x from jsonb_array_elements(public.hr4_nit_phases()) with ordinality a(x, i)
   where x->>'from' is null or (x->>'from')::date <= p_day order by i desc limit 1
$$;
-- the rule used on a day: the company's own figures where it entered them, else the official phase
create or replace function public.hr4_nit_rule(r jsonb, p_day date) returns jsonb language sql immutable set search_path = public as $$
  select jsonb_build_object('full', coalesce(nullif(r->>'full', '')::numeric, (o->>'full')::numeric), 'half', coalesce(nullif(r->>'half', '')::numeric, (o->>'half')::numeric),
      'half_w', coalesce(nullif(r->>'half_w', '')::numeric, (o->>'half_w')::numeric), 'weeks', coalesce(nullif(r->>'weeks', '')::int, (o->>'weeks')::int),
      'w', coalesce(r->'w', '{}'), 't', coalesce(r->'t', '{}'), 'ow', o->'w', 'w_min', o->'w_min', 'ref', o->'ref', 'from', o->'from', 'url', o->'url')
    from (select public.hr4_nit_official(p_day) o) x
$$;
-- an employee's weight: the company's category weight, then (Saudis only) the official category weight above its wage floor, then the wage rule
create or replace function public.hr4_nit_w(p_saudi boolean, p_wage numeric, p_cat text, r jsonb) returns numeric
language sql immutable set search_path = public as $$
  select case when p_cat is not null and nullif(r->'w'->>p_cat, '') is not null then (r->'w'->>p_cat)::numeric
              when not p_saudi then 0
              when p_cat is not null and r->'ow'->>p_cat is not null and p_wage >= coalesce((r->'w_min'->>p_cat)::numeric, 0) then (r->'ow'->>p_cat)::numeric
              when p_wage >= coalesce(nullif(r->>'full', '')::numeric, 4000) then 1
              when p_wage >= coalesce(nullif(r->>'half', '')::numeric, 3000) then coalesce(nullif(r->>'half_w', '')::numeric, 0.5) else 0 end
$$;
create or replace function public.hr4_nit_on(p_company uuid, p_day date) returns table(saudi_w numeric, total numeric)
language sql stable security definer set search_path = public as $$
  select coalesce(sum(public.hr4_nit_w(e.is_saudi, e.basic + e.housing, e.nit_cat, public.hr4_nit_rule(c.nit_rules, p_day))), 0), coalesce(sum(public.hr4_nit_t(e.nit_cat, c.nit_rules)), 0)
    from public.employees e join public.companies c on c.id = e.company_id
   where e.company_id = p_company and e.hire_date <= p_day and (e.end_date is null or e.end_date >= p_day)
     and (e.is_saudi or c.nit_other_sponsor or coalesce(e.sponsorship, '') not in ('other', 'ajeer', 'family'))
$$;
revoke all on function public.hr4_nit_phases(), public.hr4_nit_official(date), public.hr4_nit_rule(jsonb, date), public.hr4_nit_w(boolean, numeric, text, jsonb),
  public.hr4_nit_on(uuid, date) from public, anon, authenticated;

-- the series now also returns the official rule in force today, the next phase and every phase (each with its decision and link)
create or replace function public.nitaqat_series(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare td date := public.riyadh_today(); wk date := date_trunc('week', td)::date; n int; cur record; r jsonb;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select nit_rules into r from public.companies where id = p_company;
  n := (public.hr4_nit_rule(r, td)->>'weeks')::int;
  select * into cur from public.hr4_nit_on(p_company, td);
  insert into public.nitaqat_weeks(company_id, week_start, saudi_w, total) values (p_company, wk, cur.saudi_w, cur.total)
    on conflict (company_id, week_start) do update set saudi_w = excluded.saudi_w, total = excluded.total, taken_at = now();
  return (with w as (select (wk - 7 * g)::date ws from generate_series(0, n - 1) g),
    v as (select w.ws, coalesce(k.saudi_w, x.saudi_w) s, coalesce(k.total, x.total) t, k.week_start is null approx
            from w left join public.nitaqat_weeks k on k.company_id = p_company and k.week_start = w.ws
            left join lateral public.hr4_nit_on(p_company, least(w.ws + 6, td)) x on k.week_start is null)
    select jsonb_build_object('weeks', n, 'rules', r, 'official', public.hr4_nit_official(td), 'in_force', public.hr4_nit_rule(r, td),
      'next', (select x from jsonb_array_elements(public.hr4_nit_phases()) x where (x->>'from')::date > td order by (x->>'from')::date limit 1), 'phases', public.hr4_nit_phases(),
      'current', jsonb_build_object('saudi_w', cur.saudi_w, 'total', cur.total, 'pct', case when cur.total > 0 then round(cur.saudi_w / cur.total * 100, 2) else 0 end),
      'avg_saudi', round(avg(s), 2), 'avg_total', round(avg(t), 2), 'avg_pct', case when avg(t) > 0 then round(avg(s) / avg(t) * 100, 2) else 0 end,
      'approx', bool_or(approx), 'series', jsonb_agg(jsonb_build_object('week', ws, 'saudi_w', s, 'total', t, 'pct', case when t > 0 then round(s / t * 100, 2) else 0 end, 'approx', approx) order by ws)) from v);
end $$;
revoke all on function public.nitaqat_series(uuid) from public, anon;
grant execute on function public.nitaqat_series(uuid) to authenticated;

-- figures a company saved that equal the old estimate (4,000 / 3,000 / ½ / 26 weeks) are dropped, so they follow the official rule by date;
-- any other figure stays as the company entered it
update public.companies set nit_rules = nit_rules - array_remove(array[
    case when nit_rules->>'full' is not null and (nit_rules->>'full')::numeric = 4000 then 'full' end,
    case when nit_rules->>'half' is not null and (nit_rules->>'half')::numeric = 3000 then 'half' end,
    case when nit_rules->>'half_w' is not null and (nit_rules->>'half_w')::numeric = 0.5 then 'half_w' end,
    case when nit_rules->>'weeks' is not null and (nit_rules->>'weeks')::numeric = 26 then 'weeks' end], null)
 where nit_rules ?| array['full', 'half', 'half_w', 'weeks'];

-- ================= 2. Recruiting from abroad: work visa valid 24 months from issue =================
-- HRSD service «إلغاء التأشيرات»: «مدة صلاحية التأشيرة (٢٤) شهراً من تاريخ الإصدار»
-- https://www.hrsd.gov.sa/ar/ministry-services/services/%D8%A7%D9%84%D8%BA%D8%A7%D8%A1-%D8%A7%D9%84%D8%AA%D8%A3%D8%B4%D9%8A%D8%B1%D8%A7%D8%AA
-- The residence permit and medical exam deadlines stay the company's own figures «للتحقق»: no official page states them (90 days for the
-- iqama appears only in news).
alter table public.companies alter column recruit_deadlines set default '{"visa_days": 730}';
update public.companies set recruit_deadlines = recruit_deadlines || '{"visa_days": 730}' where not (recruit_deadlines ? 'visa_days');

-- ================= 3. HRDF support programmes: defaults on a new record =================
-- Employment support (HRDF programme guide for establishments, Feb 2026, pp. 34–36): 30% of the wage, +10% per factor, at most 50% of the wage
-- and SAR 3,000 a month, 24 months, wage 4,000–15,000. https://www.hrdf.org.sa/media/x4shbz33/program-guide-for-establishments-2026-en.pdf
-- Tamheer: SAR 3,000 a month paid by the Fund, 3–6 months.
-- https://www.hrdf.org.sa/en/products-and-services/programs/establishments/training/graduate-development/
-- Filled only where the record leaves the figure empty (and has no fixed amount); HR edits every figure per record.
create or replace function public.hr5_support_defaults() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.program = 'hadaf_wage' and new.monthly_amount is null then
    new.support_pct := coalesce(new.support_pct, 30); new.monthly_cap := coalesce(new.monthly_cap, 3000);
  elsif new.program = 'tamheer' and new.support_pct is null and new.monthly_amount is null then
    new.monthly_amount := 3000;
  end if;
  return new;
end $$;
revoke all on function public.hr5_support_defaults() from public, anon, authenticated;
drop trigger if exists b1_support_defaults on public.support_programs;
create trigger b1_support_defaults before insert on public.support_programs for each row execute function public.hr5_support_defaults();
update public.support_programs set support_pct = coalesce(support_pct, 30), monthly_cap = coalesce(monthly_cap, 3000)
 where program = 'hadaf_wage' and monthly_amount is null and (support_pct is null or monthly_cap is null);
update public.support_programs set monthly_amount = 3000
 where program = 'tamheer' and support_pct is null and monthly_amount is null;

-- ================= 4. Dependants' fee: no default =================
-- Stays the figure the company enters from the payment receipt «للتحقق». Official: SPA 5 Jul 2017 (https://www.spa.gov.sa/w440627),
-- SAR 100 a month per dependant from 1 Jul 2017, 200 from 1 Jul 2018; the current 400 is not on an official page Waad could open.

notify pgrst, 'reload schema';
