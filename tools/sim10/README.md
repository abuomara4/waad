# Trial of ten independent companies
`run.sh PART` (see its first lines). Everything is invented and local: Postgres 55601 and gateway 54601 (`PGP=`, `HTTP=` for a second copy), big files under `$S10`.
Order: `build` (3 min on a quiet Mac, 9 min at load 45) → `money` → `record` → `slow` → `iso` → `diff` → `load` → `crawl` → `site` → `summary`. `small` does the short proof on the companies of 60 and 8.
Limits as on the live service: signed-in calls 8 s, visitors 3 s, JIT off, ten connections. Times taken while the Mac is busy are not Waad's: look at the load written beside them.
`gate.js` stands for Supabase's front; it sends each query as text, PostgREST prepares it, so planning time is a little higher here. Not covered: the network, Supabase's own machine, realtime, storage, Edge Functions.
Build again on the day of the trial: attendance runs to yesterday, and a day without punches would make everybody absent.
