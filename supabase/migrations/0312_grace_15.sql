-- Owner decision 2026-12-22 (terms 2027-01, «الدفع والإلغاء»): a 15-day grace period after a missed payment / the end of the
-- subscription, then the subscription is suspended (read-only, data kept). 0292 set 14 days by default.
alter table public.platform_settings alter column grace_days set default 15;
update public.platform_settings set grace_days = 15 where grace_days = 14;
