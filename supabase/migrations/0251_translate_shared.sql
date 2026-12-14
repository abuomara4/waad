-- Waad's shared translation memory (owner 2026-12-13: «لكل وعد يحفظه ويستخدم في كل المنشآت»): a message the outside service
-- translated once is reused by every company, so a sentence typed in many companies is paid for once. Only short, impersonal text is
-- kept here (translate function, _shared/phrases.ts shareable): at most 200 characters, no long number, e-mail or link, no word that
-- is the name of one of the writing company's employees, never a confidential report. Keyed by the text's sha-256; holds no company,
-- no writer and no message id. Read and written only by the server function (service key).
create table if not exists public.tr_shared (
  lang text not null check (lang in ('ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh')),
  h text not null check (h ~ '^[0-9a-f]{64}$'),
  body text not null check (length(body) <= 2000),
  same boolean not null default false,
  at timestamptz not null default now(),
  primary key (lang, h)
);
alter table public.tr_shared enable row level security;
revoke all on public.tr_shared from public, anon, authenticated;
