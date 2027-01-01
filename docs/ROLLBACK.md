# Waad — rolling back a release (الرجوع لإصدار سابق)

**بالعربي باختصار:** إن خرّب إصدار شيئا: (١) أرجع ملف النظام لنسخة سابقة بـ `git revert` لـ commit النشر وارفع رقم `V` في `sw.js`؛
(٢) لا تُرجع قاعدة البيانات أبدا بحذف أو تراجع هدّام: اكتب ترحيلا جديدا يصلح الخطأ؛ (٣) إن فُقدت بيانات فاستعد من النسخة الاحتياطية
(شركة واحدة بـ *restore one company*، أو المشروع كله إلى مشروع جديد). كل خطوة تمر بالاختبارات وبالبروفة الإلزامية على نسخة البيانات الحقيقية.

Who: anyone of the Waad team with write access to the repository. Nothing here needs the Supabase dashboard except a full restore.
Tell the affected customers first (status page: admin site → «الحوادث والصيانة»), then act, then write what happened.

## 1. The app (the page people open)

Every release is one commit `Deploy <sha>: built app` that changes `site/app/index.html` (and `site/admin/index.html`).

```bash
git log --oneline -5 -- site/app/index.html        # find the release that broke and the one before it
git revert --no-edit <the bad "Deploy …" commit>    # puts the previous page back, as a new commit (history is kept)
```

Then **bump the service worker's version** so installed phones and browsers fetch the old page again at once instead of keeping the
broken one: in BOTH `app/sw.js` and `site/app/sw.js` (they must stay identical) change `const V = '…'` to a new value, rebuild
(`python3 app/build.py`), commit, push. CI runs every test, and GitHub Pages serves the reverted page within a few minutes.
A screen part loaded on demand (`app/chunks/*-<hash>.js`) is named by its content, so the old page asks for its own old parts.

The source (`app/src/`) stays as it is until the fix: the revert is for the published page only. Fix the source, then release normally.

## 2. The database: forward only

Migrations are never undone with a «down» script and rows are never deleted to go back. The older page works with a newer database
(migrations only add), so after reverting the page you usually leave the database as it is.

If a migration wrote something wrong:

1. Write the next migration (`supabase/migrations/NNNN_fix_….sql`) that puts it right: `create or replace function` for logic,
   an `update … where …` for data (always with a `where`), a new column instead of changing the meaning of an old one.
2. Run the tests (`bash supabase/tests/run.sh` → `0 failed`) and push. The deploy job **rehearses it on a copy of the real data first**
   (mandatory since 0343: no backup or no `BACKUP_PASSPHRASE` stops the release), then applies it in one transaction with
   `lock_timeout = 10s`: if a busy table keeps it waiting, it fails cleanly and nothing changes — release again at a quieter time.
3. Never edit or delete an applied migration file: `schema_migrations` already lists it and it will not run again.

## 3. Data that was lost or damaged

- **One company deleted records by mistake:** Actions → *restore one company* (dry run first, then `apply = true`); only missing rows
  come back, nothing is overwritten. At the company owner's written request. Details: `docs/BACKUP.md`.
- **The whole project is lost or damaged:** restore the newest backup into a NEW Supabase project (`docs/BACKUP.md` → Restore), point
  `config/site.json` (`supabase_url`, `supabase_key`) and the `SUPABASE_DB_URL` secret at it, release. Copies are made every 6 hours
  (the database), the attachments once a day, and the first full copy of each month is kept 12 months. At most 6 hours of data can be
  lost on the free plan (no point-in-time recovery until Supabase Pro).

## 4. Alerts that tell you something is wrong (0343)

`uptime.yml` (every 30 minutes, separate from the notify job) e-mails / WhatsApps the team (`NOTIFY_EMAIL_TO`, `WA_*`) when:
the site or the database is down (`uptime.py`, inside notify); the notify job has not run for 30 minutes or no backup succeeded for
7 hours (heartbeats in `job_beats`); browser errors or server errors jump in the last hour (3× the 7-day hourly average, with a floor);
the project's API requests in the last day reach 3× the usual (Supabase Management API `usage.api-counts`, only with
`SUPABASE_ACCESS_TOKEN`). **Egress (data out) is not measured:** Supabase offers no free API for it — watch Supabase → Usage, and set
the spend cap / usage alerts there after moving to the paid plan. Each alert kind is sent at most once per 6 hours.
Server errors (a failed call's code from the app, the Edge Functions, the database's own timer) are in the admin site → «أخطاء النظام».

## 5. A key or password leaked (rotate it)

**بالعربي:** إن ظهر مفتاح أو كلمة مرور في مكان عام (سجل Actions، رسالة، صورة شاشة، commit): غيّره فورا من مصدره، ثم حدّث السر في
GitHub، ثم أعد تشغيل ما يعتمد عليه، ثم سجّل ما حدث. لا تحذف السجل العام قبل تغيير المفتاح: التغيير هو الحماية، لا الحذف.

Order: **make the new one at its source → put it in GitHub / Supabase → check a run → revoke the old one → write it down.**
A secret is never printed in the Actions logs (they are public) and never committed; `.claude/` and `founder/` stay out of git.

| What leaked | Make a new one at | Then update | Check |
|---|---|---|---|
| Database password (inside `SUPABASE_DB_URL`) | Supabase → Project Settings → Database → *Reset database password* | GitHub → Settings → Secrets and variables → Actions (and the `production` environment) → `SUPABASE_DB_URL` | Actions → *Uptime* → Run workflow (the alerts step reads the database) |
| `service_role` / JWT secret (the server key) | Supabase → Project Settings → API → *Generate new JWT secret* / roll the API keys (this signs every user out and changes the public `anon` key too) | `config/site.json` `supabase_key` (the new anon key) → build → release; Edge Functions get the new service key by themselves | sign in on the live site; Admin site → «أخطاء النظام» shows no new `edge` errors |
| `SUPABASE_ACCESS_TOKEN` | supabase.com → Account → Access Tokens: revoke, create a new one (same scopes; it expires 2027-11-10) | the `SUPABASE_ACCESS_TOKEN` secret | the next deploy's *apply migrations* step |
| `BACKUP_REPO_TOKEN` | GitHub → Settings → Developer settings → Fine-grained tokens: revoke, create (Contents read/write on the backup repository only) | the `BACKUP_REPO_TOKEN` secret | Actions → *backup every 6 hours* → Run workflow |
| `BACKUP_PASSPHRASE` | a new passphrase in the password manager (12+ characters) | the `BACKUP_PASSPHRASE` secret; run a backup at once | the next deploy's rehearsal (it opens the newest copy). Keep the OLD passphrase too until the old copies expire (30 days; monthly copies 12 months) — they open only with it |
| Mail / WhatsApp / push keys (`MAIL_SMTP_PASSWORD`, `NOTIFY_GMAIL_APP_PASSWORD`, `WA_TOKEN`, `FCM_SERVICE_ACCOUNT`, `APNS_KEY_P8`) | the provider's console (Google account → App passwords, Meta Business → System users, Firebase → Service accounts, Apple Developer → Keys) | the matching secret | Actions → *notify new requests* → Run workflow (test) |
| Edge Function secrets (`MOYASAR_SECRET_KEY`, `MOYASAR_WEBHOOK_SECRET`, `TURNSTILE_SECRET`, `AZURE_TRANSLATOR_KEY`, `MS_MAIL_CLIENT_ID` and its Microsoft app secret) | the provider's dashboard | Supabase → Edge Functions → Secrets | one real action (a test payment in test mode, a translation, a law-firm application) |
| A company's own API key / webhook secret | the company owner: Settings → API / Webhooks → revoke and create | — (inside Waad) | the company's own system |

If the leaked value reached a commit: rotate first, then remove it from the file in a new commit; the old commit stays in history, which
is why rotating — not rewriting history — is what protects you. Then open an incident (`the incident plan kept by the owner`) and, if company data
could have been read, follow the PDPL notification steps there.
