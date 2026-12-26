# Waad (وعد) — bilingual HR + ERP for Saudi SMEs

Owner: Abdulaziz Al-Fawzan (HR professional, Riyadh). Reply in Arabic, concise, direct, show trade-offs.
Everything is bilingual Arabic (RTL, default) + English, must follow Saudi Labor Law, work on desktop + mobile.
Free-tier only (Supabase free plan + GitHub). One account owns up to 10 separate companies (0244, any plan, each its own subscription) or a group of companies (0140, «مؤسسات»). Platform admin sees only subscription metadata, never company data.

## What this is
A single-file vanilla-JS web app (no framework, no bundler) with a Supabase (Postgres + PostgREST + Auth) backend.
The whole frontend is concatenated into ONE self-contained HTML file and hosted statically.

## Layout
- `app/src/*.js` + `app/src/style.css` — the source. Each module registers routes on `VIEWS['#/...']`.
- `app/build.py` — concatenates `app/i18n/en.tsv` (as a `const EN = {...}`) + an EXPLICIT list of `src/*.js` into `app/waad-app.html`. The file list is hard-coded in build.py (not a glob) — add new src files there.
- `app/i18n/en.tsv` — Arabic→English, one pair per `\t` line. UI is authored in Arabic; `tr()` translates each Arabic run at render time. Add entries with `echo 'arabic|english' | python3 app/i18n/add.py` (it re-sorts). `python3 app/i18n/extract.py` MUST print `0 missing` (it also counts texts missing from the five workers' languages in `app/src/i18n_xl.js`: add them there too).
- `supabase/migrations/NNNN_*.sql` — ordered DB migrations (RLS on every table; `has_role(company, roles[])` gates access).
- `supabase/tests/run.sh` — spins a throwaway Postgres, applies all migrations + test files, must end `… 0 failed`.
- `app/tests/e2e_app.py` — Playwright end-to-end against the dev server.
- `devserver/start.sh app` — serves the built app on port 54321 with a mock Supabase; needs a FRESH DB each run (restart between runs).
- `site/` — the published website (built by `python3 site/build.py` from `site/layout.html` + `site/pages/*.html`; edit those, never the built files), the system `site/app/index.html` and the admin site `site/admin/index.html` (both copied from the app build by CI). Details: `docs/map/platform.md`.
- `docs/map/` — where everything is. Read the file for the area you work on, not all of them:
  - `app.md` (GENERATED on every build by `docs/map/make.py`): screen route → source file, function → file.
  - `db.md` (GENERATED): table / database function → the last migration that defines it.
  - `hr.md` HR, payroll, attendance, leave, recruitment, self-service · `finance.md` books, tax, zakat, ZATCA, leases, groups ·
    `operations.md` sales, POS, purchasing, stock, manufacturing, projects, customer service · `security.md` permissions, departments,
    branches, reviews, API/SSO · `reports.md` dashboards, reports, forecasts · `platform.md` website, admin site, plans, jobs, storage,
    demo, apps, brand, Rasheed, guides, batch decisions. These hold the owner's decisions per feature: check them before changing a feature.
- Saudi Labor Law rules with their sources: `site/kb/articles.py` (every figure cited by article, official consolidated law on hrsd.gov.sa) and `site/kb/labor_law.json` (the articles' text); the legal logic sits in the migrations next to its article. Any change needs a cited source.

## Always-on rules (details in docs/map/)
- Never invent legal facts, rates or articles: cite the official source. Never claim a government integration (Mudad, Qiwa, GOSI, Muqeem, Seha, Nafath): Waad prepares files, the user uploads. Government links wait for the own domain (owner's decision).
- No company data to outside services or outside AI (OCR, CV reading, Rasheed run inside Waad). One owner-approved exception: team chat message text to Microsoft Translator (0248, a company can turn it off). Free tier only.
- Security (0126, 0138, 0150): a permission test on `my_employee()` is never NULL-able (`not coalesce(…, false)`); revoke internal helpers from `public, anon, authenticated`; a definer function listing staff or branch documents calls `emp_branch_ok` / `branch_ok`; every definer function sets `search_path`; every table has RLS; wrap `auth.uid()` as `(select auth.uid())` in policies. Policies check SETS, never a definer function per row (0219, load test at 5,000 employees): `c IN (SELECT role_cos(roles))`, `c IN (SELECT perm_cos(perm))`, `x IN (SELECT my_emp_ids())`, `c IN (SELECT unscoped_cos()) OR emp_branch_ok(…)`; a new policy written with `has_role(company_id, …)` per row makes big companies slow. `10_test_all.sql` calls every function as an outsider; anon functions are whitelisted there.
- Departments apart (0193/0195): only owner/admin see every department; `fin_can` is the data rule, `dept_can` / client `navCan` the menu/report rule.
- Two-step verification (0049, 0201): `aal_ok()` inside every role check; a company may require it for management (`mfa_required`).
- i18n: UI text in Arabic, `tr()` translates runs; keep code comments in English; files excluded from extract (list in `app/i18n/extract.py`): i18n_en, letters, legal, forms_lib, help_lib, guide_lib, welcome, receipt_text, words, whatif, cvmatch, support_lib, export_lib, assistant, assistant_engine, assistant_kb, i18n_xl, rptpure. Workers' languages = `i18n_xl.js`.
- Money: the Saudi riyal sign everywhere (`money()`); pure functions with tests for money/legal logic. Plan prices live in 0242 (second edition; 0172 = first edition, kept for current subscribers), `site/pages/pricing.html`, `site/pages/one-system.html`, `site/assistant_site.js` — keep them in sync. Departments by plan: `tier_ok` / `tier_cos` in SQL, `tierOn` / `TIER_ROUTES` in core.js.
- Keep `app/sw.js` and `site/app/sw.js` identical (bump `V`). A new external host goes into the CSP in `app/build.py`. The Actions logs are public: print counts only.
- Never use the browser pane on the dev server for sign-ups (it talks to the live Supabase): Playwright scripts only. Never commit signing keys or secrets, `.claude/` or `founder/`.
- Publish only after the owner says so; every release gets a line in `site/kb/changelog.py`.

## Build / test (run before every commit)
```
python3 app/build.py                 # -> app/waad-app.html  (print is code-point count, not bytes)
python3 app/i18n/extract.py          # must say "0 missing"
bash supabase/tests/run.sh           # must say "0 failed"   (needs docker/postgres)
python3 supabase/tests/live_like.py  # must say "live-like: OK": text patches anchor on code, never on a comment (live 0001-0056 have none)
deno test --allow-read supabase/functions/_shared/   # ZATCA e-invoice tests, must pass
```

## Deploy — automated by CI (this replaces all manual steps)
A push that changes only the marketing website (site/ except site/app and site/admin) or texts (docs, *.md) skips the full system tests: the `changes` job routes it to the quick `website` job (`site/build.py` output must match the committed pages, then `site/tests/site_check.py` opens every page, checks internal links and the calculators). GitHub Pages already serves those pages from main. Anything else runs the full tests below.
`.github/workflows/deploy.yml`: on push to `main` it runs the DB tests + i18n check + build + browser tests, then (main only) applies NEW Supabase migrations and publishes the app.
One repository secret the owner adds once (Settings → Secrets and variables → Actions):
- `SUPABASE_DB_URL` — Supabase → Project Settings → Database → connection string (URI, session pooler).
Publishing needs no token: the deploy job commits the built app to `site/app/index.html` on `main` with its own `GITHUB_TOKEN` (no `[skip ci]` tag: a GITHUB_TOKEN push starts no workflow, and the tag made Cloudflare Pages skip the build), and GitHub Pages serves `main` /.
First deploy treats migrations up to `supabase/BASELINE` as already applied by hand and applies the rest.
After that: edit source → build + tests green → commit → push. CI migrates Supabase and deploys. No manual SQL editor, no manual file upload.

## Conventions
- Money/legal logic = pure functions with tests. Never invent legal facts or rates; verify and cite.
- Keep the app one self-contained file; external scripts only from allowed CDNs; inline CSS/JS.
- Roles: owner/admin/hr/finance/accountant/storekeeper/sales/purch + employee. Modules gated by `company_subscriptions.modules`.

## Live
Hosted via GitHub Pages: system at `abuomara4.github.io/waad/site/app/`, landing page at `/waad/site/`, admin site at `/waad/site/admin/`. The repo-root `index.html` only redirects to `site/app/` (keeps query + hash). Cloudflare Pages `waad-4k1.pages.dev` serves the landing page.
Local testing on macOS: `brew install postgresql@16`, then run tests with `LC_ALL=en_US.UTF-8 PG_BIN=/opt/homebrew/opt/postgresql@16/bin PATH=/opt/homebrew/opt/postgresql@16/bin:$PATH`. Browser tests need `pip install playwright==1.49.1 openpyxl pillow numpy opencv-python-headless`. Current built app SHA is in the repo's latest commit on `site/app/index.html`.
