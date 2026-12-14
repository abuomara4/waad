-- The workplace phrasebook's packed index (0250/0251): ~200,000 wordings, too big to upload inside the translate function (the
-- Edge Functions upload refused it with 413), so the deploy job writes it here (supabase/functions/_shared/phrase_index.ts, gzip +
-- base64, only when it changed: `h` = sha-256 of that file) and the function reads it once per instance. Read only by the server.
create table if not exists public.tr_phrase_index (
  id int primary key default 1 check (id = 1),
  h text not null,
  gz text not null,
  at timestamptz not null default now()
);
alter table public.tr_phrase_index enable row level security;
revoke all on public.tr_phrase_index from public, anon, authenticated;
