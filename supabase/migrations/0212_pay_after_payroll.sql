-- 0212 — «ادفع بعد أول مسير صحيح» (owner's go-ahead 2026-12-06, after the buyer panel: buyers want to see their own payroll
-- come out right before paying). A trial does not end before the company approves its first real payroll run:
--  * while no payroll run has been approved, the trial carries on past trial_ends, for at most 45 more days;
--  * the day the first run is approved, the trial gets at least 7 more days to decide (trial_ends = max(trial_ends, day + 7)).
-- One column records the proof; module_on (the gate every module check uses) and the client's subLive read the same rule.

alter table public.company_subscriptions add column if not exists payroll_proven_on date;
-- companies that already approved a payroll are proven
update public.company_subscriptions s set payroll_proven_on = x.d
  from (select company_id, min(coalesce(approved_at::date, make_date(year, month, 1))) d from public.payroll_runs where status in ('approved','paid') group by company_id) x
 where x.company_id = s.company_id and s.payroll_proven_on is null;

-- the last day a trial is live: its end date, or up to 45 days later while no payroll has been approved yet
create or replace function public.trial_live_until(p_trial_ends date, p_proven date) returns date
language sql immutable as $$
  select case when p_trial_ends is null then null when p_proven is null then p_trial_ends + 45 else p_trial_ends end
$$;

create or replace function public.module_on(p_company uuid, p_module text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select p_module = any(s.modules) and case s.status
            when 'active' then s.sub_ends is null or s.sub_ends >= current_date
            when 'trial' then s.trial_ends is null or public.trial_live_until(s.trial_ends, s.payroll_proven_on) >= current_date
            else false end
     from public.company_subscriptions s where s.company_id = p_company), true)
$$;

-- the first approved payroll run proves it, and leaves at least 7 days to decide
create or replace function public.payroll_proves_trial() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status in ('approved','paid') and old.status is distinct from new.status then
    update public.company_subscriptions
       set payroll_proven_on = public.riyadh_today(),
           trial_ends = case when status = 'trial' and trial_ends is not null then greatest(trial_ends, public.riyadh_today() + 7) else trial_ends end
     where company_id = new.company_id and payroll_proven_on is null;
  end if;
  return new;
end $$;
drop trigger if exists payroll_proves_trial on public.payroll_runs;
create trigger payroll_proves_trial after update of status on public.payroll_runs for each row execute function public.payroll_proves_trial();

revoke all on function public.payroll_proves_trial() from public, anon, authenticated;
revoke all on function public.trial_live_until(date, date) from public, anon;
grant execute on function public.trial_live_until(date, date) to authenticated;
notify pgrst, 'reload schema';
