#!/usr/bin/env bash
# Database backup every 6 hours (0343; was daily), encrypted before it leaves the runner (the repository is public; artifacts can be downloaded
# by any signed-in GitHub user, so nothing is ever stored unencrypted).
#   in : DB (connection URI), BACKUP_PASSPHRASE (the owner's own passphrase, kept in a password manager), OUT (folder),
#        FILES (1 = with the stored attachments, the daily full copy; 0 = the database only, the 6-hour copies in between)
#   out: $OUT/waad-backup-<date>-<HHMM>.tar.gz.enc  =  public schema with its permissions (pg_dump custom format) + sign-in accounts, their sign-in methods and two-step factors (JSON lines)
#        + the stored attachments (files/ + files.tsv with their checksums) + who may run each function / read each table (acl.tsv)
# Restore: see docs/BACKUP.md.
set -euo pipefail
DB="$(printf '%s' "${DB:-}" | tr -d '[:space:]')"
case "$DB" in postgres://*|postgresql://*) ;; *) echo "::error::SUPABASE_DB_URL is missing or not a connection URI"; exit 1;; esac
[ -n "${BACKUP_PASSPHRASE:-}" ] || { echo "::error::Add the BACKUP_PASSPHRASE secret first — the backup is never stored unencrypted"; exit 1; }
[ ${#BACKUP_PASSPHRASE} -ge 12 ] || { echo "::error::BACKUP_PASSPHRASE must be 12 characters or more"; exit 1; }
PGBIN="${PGBIN:-}"; OUT="${OUT:-backup}"; FILES="${FILES:-1}"; D=$(date -u +%Y-%m-%d-%H%M); W=$(mktemp -d)
mkdir -p "$OUT"
# with its permissions (security review WAD-07): the revokes that keep internal functions from anon and signed-in callers are part of
# the copy, so a restored database is not more open than the live one
"${PGBIN}pg_dump" -d "$DB" -Fc --schema=public --no-owner -f "$W/public.dump"
# the expected permissions, to compare after a restore (the drill does): one line per function and table
"${PGBIN}psql" -X -q -d "$DB" -v ON_ERROR_STOP=1 -c "\copy (select 'f', p.oid::regprocedure::text, has_function_privilege('anon', p.oid, 'execute'), has_function_privilege('authenticated', p.oid, 'execute') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and not exists(select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e') union all select 't', c.relname, has_table_privilege('anon', c.oid, 'select,insert,update,delete'), has_table_privilege('authenticated', c.oid, 'select,insert,update,delete') from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r','v') order by 1, 2) to '$W/acl.tsv'"
# the attachments kept in Storage (0198): copied with their checksums; a failure still leaves the database copy, then the job fails
# (0343) the 6-hour copies in between carry the database only: the attachments stay in Storage and are copied once a day; the
# archive then says so (files.skipped), so a restore takes the attachments from the newest full copy
fs=0; fx=""
if [ "$FILES" = 0 ]; then
  mkdir -p "$W/files"; printf 'path\tbytes\tsha256\n' > "$W/files.tsv"; printf 'database-only copy: take files/ from the newest daily full copy\n' > "$W/files.skipped"; fx=files.skipped
else
  PGBIN="$PGBIN" python3 .github/scripts/backup_files.py "$W" || fs=$?
  mkdir -p "$W/files"; [ -f "$W/files.tsv" ] || { printf 'path\tbytes\tsha256\n' > "$W/files.tsv"; fs=1; }
fi
"${PGBIN}psql" -X -q -d "$DB" -v ON_ERROR_STOP=1 -c "\copy (select row_to_json(u) from auth.users u order by u.created_at) to '$W/auth_users.jsonl'"
# the Google sign-in links and the two-step verification factors (review 2026-12-15): without them a rebuilt project loses the link to
# Google accounts and every user's second step, so a password alone would pass aal_ok(). The TOTP secrets stay inside the encrypted
# archive. A failure keeps the rest of the copy and turns the run red, like missing attachments.
for t in identities mfa_factors; do
  "${PGBIN}psql" -X -q -d "$DB" -v ON_ERROR_STOP=1 -c "\copy (select row_to_json(x) from auth.$t x order by x.created_at) to '$W/auth_$t.jsonl'" \
    || { echo "::warning::auth.$t could not be copied"; rm -f "$W/auth_$t.jsonl"; fs=1; }
done
printf 'Waad backup %s (UTC)\npublic.dump: pg_restore --no-owner -d <db> public.dump (permissions included; compare with acl.tsv)\nauth_users.jsonl: sign-in accounts, one JSON per line (password hashes only)\nauth_identities.jsonl: how each account signs in (e-mail, Google), one JSON per line\nauth_mfa_factors.jsonl: two-step verification factors (TOTP secrets: keep this archive encrypted), one JSON per line\nfiles/: the stored attachments by their path, files.tsv: path, bytes, sha256 (upload them to the bucket «files» at the same paths)\nfiles.skipped (6-hour copies only): no attachments in this copy, take them from the newest daily full copy\n' "$D" > "$W/README.txt"
tar -C "$W" -czf "$W/b.tar.gz" public.dump auth_users.jsonl $(cd "$W" && ls auth_identities.jsonl auth_mfa_factors.jsonl 2>/dev/null) acl.tsv files.tsv files $fx README.txt
openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass env:BACKUP_PASSPHRASE -in "$W/b.tar.gz" -out "$OUT/waad-backup-$D.tar.gz.enc"
rm -rf "$W"
echo "backup ready: $OUT/waad-backup-$D.tar.gz.enc ($(du -h "$OUT/waad-backup-$D.tar.gz.enc" | cut -f1))"
[ "$fs" = 0 ] || exit 1   # saved and uploaded (the upload step runs anyway), but the run shows red: some attachments are missing
