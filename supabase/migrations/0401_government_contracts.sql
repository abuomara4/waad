-- 0401 — government contracts: the final guarantee's deadline and the cap on delay penalties
-- Source: Government Tenders and Procurement Law, Royal Decree M/76 of 27/2/1448H, Umm Al-Qura 4 September 2026
--   (uqn.gov.sa/decisions-and-regulations/4001762), and its Implementing Regulation, Minister of Finance decision 443 of 12/6/1448H,
--   Umm Al-Qura 4 December 2026 (uqn.gov.sa/decisions-and-regulations/4002573).
--   Art. 59/1: a final guarantee of 5% of the contract value within 15 working days of being told of the award; the government body may
--     extend by the same period once; a higher percentage needs the Minister's approval and is stated in the tender papers (Regulation 100).
--   Art. 59/2: not required when the value is SAR 300,000 or less, and in the other cases it lists (the user marks those).
--   Art. 63: the value of a contract includes its taxes, so the value is asked for with VAT and is not taken from projects.contract_value.
--   Art. 70: delay penalty at most 6% of a supply contract, 15% of the others. Art. 71: at most 15% for services of continuous performance.
--     Both may be raised by the Minister's prior approval when the bidders were told.
--   Regulation, Art. 1: a working day is a day of official work in the Kingdom (Sunday to Thursday, the company's list of holidays left out).
--   Art. 101: in force once 120 days have passed since publication: 4 September 2026 + 120 = 2 January 2027. Earlier awards get no figure.

alter table public.projects add column if not exists gov_type text check (gov_type in ('supply','service','other'));
alter table public.projects add column if not exists gov_award_date date;
alter table public.projects add column if not exists gov_value numeric(14,2) check (gov_value is null or gov_value > 0);
alter table public.projects add column if not exists gov_lg_pct numeric(5,2) check (gov_lg_pct is null or gov_lg_pct between 0.01 and 100);
alter table public.projects add column if not exists gov_penalty_pct numeric(5,2) check (gov_penalty_pct is null or gov_penalty_pct between 0.01 and 100);
alter table public.projects add column if not exists gov_lg_extended boolean not null default false;
alter table public.projects add column if not exists gov_lg_exempt boolean not null default false;

-- the n-th working day after a date
create or replace function public.govc_workday(p_from date, p_n int, p_off date[] default '{}') returns date
language sql immutable set search_path = public as $$
  select d from (select g::date d, row_number() over (order by g) n from generate_series(p_from + 1, p_from + p_n * 3 + 60, interval '1 day') g
    where extract(dow from g) not in (5, 6) and g::date <> all(coalesce(p_off, '{}'))) x where n = p_n
$$;

-- the figures of one contract; no table is read here
create or replace function public.govc_terms(p_type text, p_award date, p_value numeric, p_lg_pct numeric, p_pen_pct numeric, p_extended boolean, p_exempt boolean, p_off date[] default '{}')
returns jsonb language sql immutable set search_path = public as $$
  select case when p_type is null then null
    when p_award < date '2027-01-02' then jsonb_build_object('state', 'before')
    when p_award is null or p_value is null then jsonb_build_object('state', 'missing')
    else jsonb_build_object('state', 'ok', 'value', p_value,
      'penalty_pct', coalesce(p_pen_pct, case p_type when 'supply' then 6 else 15 end),
      'penalty_max', round(p_value * coalesce(p_pen_pct, case p_type when 'supply' then 6 else 15 end) / 100, 2),
      'lg_required', p_value > 300000 and not coalesce(p_exempt, false),
      'lg_why', case when p_value <= 300000 then 'small' when p_exempt then 'exempt' end,
      'lg_pct', coalesce(p_lg_pct, 5), 'lg_amount', round(p_value * coalesce(p_lg_pct, 5) / 100, 2),
      'lg_due', public.govc_workday(p_award, case when p_extended then 30 else 15 end, p_off)) end
$$;

-- one project, with the final guarantees recorded on it
create or replace function public.govc_of(p_project uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select t || jsonb_build_object('lg_have', h.a, 'lg_ok', case when (t->>'lg_required')::boolean then h.a >= (t->>'lg_amount')::numeric else true end,
      'days', (t->>'lg_due')::date - public.riyadh_today())
    from public.projects p
    cross join lateral (select public.govc_terms(p.gov_type, p.gov_award_date, p.gov_value, p.gov_lg_pct, p.gov_penalty_pct, p.gov_lg_extended, p.gov_lg_exempt,
      array(select day from public.holidays where company_id = p.company_id and day > p.gov_award_date)) t) x
    cross join lateral (select coalesce(sum(f.amount), 0) a from public.bank_facilities f
      where f.project_id = p.id and f.kind = 'lg' and f.lg_type = 'performance' and f.status = 'active' and f.expiry >= public.riyadh_today()) h
    where p.id = p_project
$$;

create or replace function public.project_govc(p_project uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_proj_of(p_project);
  perform public.doc_scope_need('projects', p_project);
  return public.govc_of(p_project);
end $$;

-- the bell: awards whose final guarantee is not recorded yet, for the projects office and the project's own manager
create or replace function public.govc_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); al boolean := coalesce(public.proj_can(p_company), false);
begin
  if not al and me is null then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'no', q.no, 'name', q.name, 'due', q.g->'lg_due', 'days', q.g->'days') order by q.g->>'lg_due')
    from (select p.id, p.no, p.name, public.govc_of(p.id) g from public.projects p
      where p.company_id = p_company and p.gov_type is not null and p.gov_award_date is not null and p.status in ('active','on_hold') and (al or coalesce(p.manager_id = me, false))
        and (p_company in (select public.unscoped_cos()) or p.id in (select public.scoped_docs('projects')))) q
    where q.g->>'state' = 'ok' and not (q.g->>'lg_ok')::boolean), '[]');
end $$;

revoke all on function public.govc_workday(date, int, date[]), public.govc_terms(text, date, numeric, numeric, numeric, boolean, boolean, date[]), public.govc_of(uuid) from public, anon, authenticated;
revoke all on function public.project_govc(uuid), public.govc_alerts(uuid) from public, anon;
grant execute on function public.project_govc(uuid), public.govc_alerts(uuid) to authenticated;
