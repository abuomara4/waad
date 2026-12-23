# Waad — backup (every 6 hours) and restore

**When (0343):** `.github/workflows/backup.yml` runs **every 6 hours** — 05:00, 11:00, 17:00 and 23:00 Riyadh — and on demand
(Actions → *backup every 6 hours* → *Run workflow*). The 05:00 run (and a run started by hand) is the **full copy** with the stored
attachments; the three in between copy the database only (a few minutes each: the attachments sit safely in Storage and the archive
carries `files.skipped` saying so — a restore takes `files/` from the newest full copy). So at most 6 hours of data can be lost until
the paid plan's point-in-time recovery. Each run writes a heartbeat (`job_beat('backup', …)`): no successful backup for 7 hours alerts
the team (`.github/scripts/health_alerts.py`, from `uptime.yml`). The file is named `waad-backup-YYYY-MM-DD-HHMM.tar.gz.enc`.

**Monthly copies (0343):** the first full copy of each month is kept a second time as the release `waad-monthly-YYYYMM` for
**12 months** (the other copies 30 days), with the same encryption. This needs the private repository below: a workflow artifact of
this public repository cannot be kept longer than 90 days, so without `BACKUP_REPO` there are no monthly copies (a warning says so).
Tested by `backup_store_test.py`.

**What:** each run
It dumps the `public` schema (all company data) **with its permissions**, the sign-in accounts, **the stored attachments**
(Storage bucket `files`, each with its SHA-256 in `files.tsv`, fetched through the `files` function's `backup` action with the
database-kept sweep key) and **the expected permissions** of every function and table (`acl.tsv`), **encrypts** the archive with the owner's
passphrase (`BACKUP_PASSPHRASE` secret, AES-256, PBKDF2) and keeps it 30 days (in the private repository, or as the run's artifact `waad-backup`).
The repository is public, so an unencrypted copy is never stored; without the passphrase the file is useless — keep the
passphrase in a password manager. If it is lost, old backups cannot be opened (set a new one; new backups use it).

**Private storage (0340):** an artifact of a public repository can be downloaded by any signed-in GitHub user. With two secrets the
copy goes to the owner's **private** repository instead (a release `waad-backup-YYYYMMDD-HHMMSS`, kept 30 days) and is no longer
uploaded here; a public target is refused, and a failed private upload never falls back to the public artifact
(`.github/scripts/backup_store.sh`, tested by `backup_store_test.py`). The restore drill and the pre-release rehearsal read from it.
The owner's steps, once: (1) GitHub → New repository → **Private** (e.g. `waad-backups`); (2) Settings → Developer settings →
Fine-grained tokens → only that repository, *Contents: Read and write*, expiry ≤ 1 year; (3) in this repository Settings → Secrets →
Actions (environment `production`): `BACKUP_REPO` = `owner/waad-backups`, `BACKUP_REPO_TOKEN` = the token. Restoring then starts
with: the private repository → Releases → the newest → download the `.enc` file. Copies inside the Kingdom wait for the hosting move.

**Restore** (on a computer with `openssl` and PostgreSQL 17 client tools):

```bash
# 1. download the newest copy: the private repository → Releases (or Actions → backup every 6 hours → a run → waad-backup), unzip it
openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -in waad-backup-YYYY-MM-DD-HHMM.tar.gz.enc -out backup.tar.gz   # asks for the passphrase
tar -xzf backup.tar.gz            # public.dump, auth_users.jsonl, auth_identities.jsonl, auth_mfa_factors.jsonl, acl.tsv, files.tsv, files/, README.txt
# 2. look before you restore: list what is inside
pg_restore -l public.dump | head
# 3. restore into a NEW, empty Supabase project (never over the live one without a reason):
#    apply supabase/migrations first is NOT needed — the dump carries the tables; then
pg_restore --no-owner --clean --if-exists -d "postgresql://…new project…" public.dump
# 4. put the permissions back exactly (Supabase grants new objects to everyone by default: without this step a restored database
#    let anonymous callers run 1,359 internal functions instead of 46 — security review WAD-07, measured 2026-12-15)
psql -d "postgresql://…new project…" -v acl=acl.tsv -f .github/scripts/acl_restore.sql
# 5. upload every file under files/ to the new project's private bucket «files» at the same path (the rows point at those paths)
```

`auth_users.jsonl` holds the sign-in accounts (one JSON per line, password hashes only); they are re-created in the new
project's `auth.users` only if the whole project has to be rebuilt — ask for help with that step.
`auth_identities.jsonl` (how each account signs in: e-mail or Google) and `auth_mfa_factors.jsonl` (two-step verification factors,
with their TOTP secrets — another reason the archive is never stored unencrypted) are in backups made since 2026-12-15. In a rebuild
they go back after `auth.users` and in this order: users → identities → mfa_factors (each row's `user_id` points at a user). Without
them Google users would not reach their accounts and everyone who turned on two-step verification would sign in with the password
alone; if they cannot be restored, require two-step verification for management in every company (`mfa_required`) until people
enrol again.

**Restore drill (automatic):** `.github/workflows/restore-drill.yml` runs on the 1st of every month (and on demand:
Actions → *restore drill* → *Run workflow*). It downloads the latest backup, decrypts it with `BACKUP_PASSPHRASE`, restores
it into a throwaway PostgreSQL on the runner (gone when the job ends) and checks: every table is back, the key tables have
data, every journal entry balances. The log prints only PASS / FAIL lines — never data or counts (the logs are public).
A failed drill shows as a failed run in Actions: fix it before you need the backup.

Restoring into a plain PostgreSQL (not a Supabase project): first run `create schema extensions; create extension pgcrypto with schema extensions;` — the dump's column defaults call `extensions.gen_random_bytes`, and without it four token tables (kiosks, RFQ links, website chats, file sweep) are skipped. Found by the deploy rehearsal on 2026-12-08; `restore_drill.sh` does it.

**Since 2026-12-15 (security review WAD-01, WAD-07):** the backup keeps the permissions and the attachments. The job turns red when
some attachments could not be copied, and still keeps the database copy. The drill restores with the permissions, runs
`acl_restore.sql`, then checks every function and table against `acl.tsv`, every file against its checksum, and that every path
the restored rows point at is in the backup. Backups made before this have no `acl.tsv` / `files.tsv`: the drill notes it.
The drill also checks `auth_identities.jsonl` and `auth_mfa_factors.jsonl` when the backup has them (each line readable, every row
belongs to an account in `auth_users.jsonl`, not empty when the live database has rows); older backups without them are noted.

**Restore one company (0339):** a company that deleted records by mistake gets them back without touching any other company:
Actions → *restore one company* → *Run workflow* with the company's id (admin site → the company page) and, optionally, the run id
of an older daily backup. `apply = false` (the default) only prints, per table, how many of the company's rows the backup holds that
the live database lacks now (counted inside a transaction that is rolled back). Run again with `apply = true` to write them in one
transaction. Only missing rows are inserted (`on conflict do nothing`): a row that still exists — even if it was changed since — is
left as it is; columns added after the backup take their defaults. The rows are read by `.github/scripts/company_rows.py` from a
throwaway copy of the backup on the runner (parents before children by foreign key); the log prints counts only. Stored attachments
of restored rows: upload them from the backup's `files/` folder to the bucket at the same path (the counts line says how many).
Do it at the company owner's written request (the team never reads company data).

**Rolling back a release:** `docs/ROLLBACK.md` (the app page, forward-only database fixes, which backup to restore). The deploy's
rehearsal of new migrations on the newest backup is mandatory since 0343: without `BACKUP_PASSPHRASE` or a backup, nothing is released.
