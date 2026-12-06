-- 0213 — the owner shortens the «ادفع بعد أول مسير صحيح» cap (0212) from 45 to 21 days (2026-12-07): 14 + 21 days covers one
-- full monthly payroll cycle from any sign-up date, then at least 7 days to decide after the first approved run.
create or replace function public.trial_live_until(p_trial_ends date, p_proven date) returns date
language sql immutable as $$
  select case when p_trial_ends is null then null when p_proven is null then p_trial_ends + 21 else p_trial_ends end
$$;
revoke all on function public.trial_live_until(date, date) from public, anon;
grant execute on function public.trial_live_until(date, date) to authenticated;
notify pgrst, 'reload schema';
