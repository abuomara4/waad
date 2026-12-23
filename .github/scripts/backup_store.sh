#!/usr/bin/env bash
# Where the encrypted daily backup is kept (0340, «غير مناسبة» 76: a workflow artifact of this PUBLIC repository can be downloaded
# by any signed-in GitHub user; encrypted, but it should not be public). With the two secrets below the copy goes to the owner's
# PRIVATE repository as a release (kept 30 days) and is never uploaded here. 0343: the first full copy of each month (MONTHLY=1, the
# copy with the attachments) is kept a second time as «waad-monthly-YYYYMM» for 12 months (a payroll or zakat file asked for a year later):
#   BACKUP_REPO        owner/name of a private repository (the script refuses a public one)
#   BACKUP_REPO_TOKEN  a fine-grained token with «Contents: read and write» on that repository only (passed as GH_TOKEN)
# Usage: backup_store.sh put DIR   — upload DIR/*.enc            exit 3 = not configured (the caller keeps the old artifact)
#        backup_store.sh get DIR   — download the newest copy    exit 3 = not configured (the caller reads the artifact)
# The log shows counts and dates only: no repository name, no file content.
set -euo pipefail
mode="${1:-}"; dir="${2:-}"
[ -n "$mode" ] && [ -n "$dir" ] || { echo "usage: backup_store.sh put|get DIR"; exit 2; }
if [ -z "${BACKUP_REPO:-}" ] || [ -z "${GH_TOKEN:-}" ]; then
  [ "$mode" = put ] && echo "::warning::BACKUP_REPO / BACKUP_REPO_TOKEN not set: the backup stays a workflow artifact of this public repository (encrypted). See docs/BACKUP.md."
  exit 3
fi
echo "::add-mask::$BACKUP_REPO"
priv=$(gh api "repos/$BACKUP_REPO" -q .private 2>/dev/null || echo "none")
[ "$priv" = "true" ] || { echo "::error::the backup repository is not private or not reachable with the token: refused"; exit 1; }
case "$mode" in
  put)
    ls "$dir"/*.enc >/dev/null 2>&1 || { echo "::error::no encrypted files to store"; exit 1; }
    tag="waad-backup-$(date -u +%Y%m%d-%H%M%S)"
    gh release create "$tag" "$dir"/*.enc -R "$BACKUP_REPO" --title "$tag" --notes "Encrypted backup (AES-256, BACKUP_PASSPHRASE). Kept 30 days." >/dev/null
    echo "stored: $(ls "$dir"/*.enc | wc -l | tr -d ' ') files in the private repository"
    if [ "${MONTHLY:-0}" = 1 ]; then
      mt="waad-monthly-$(date -u +%Y%m)"
      if gh release view "$mt" -R "$BACKUP_REPO" >/dev/null 2>&1; then echo "monthly copy: already kept for this month"
      else gh release create "$mt" "$dir"/*.enc -R "$BACKUP_REPO" --title "$mt" --notes "Encrypted monthly backup (AES-256, BACKUP_PASSPHRASE). Kept 12 months." >/dev/null; echo "monthly copy: kept for 12 months"; fi
    fi
    # keep 30 days: older releases and their tags are removed (the same retention as the old artifact)
    cut=$(date -u -d '30 days ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-30d +%Y-%m-%dT%H:%M:%SZ)
    old=$(gh release list -R "$BACKUP_REPO" -L 200 --json tagName,createdAt -q ".[] | select(.tagName | startswith(\"waad-backup-\")) | select(.createdAt < \"$cut\") | .tagName" || true)
    n=0; for t in $old; do gh release delete "$t" -R "$BACKUP_REPO" --cleanup-tag -y >/dev/null && n=$((n+1)); done
    echo "older than 30 days removed: $n"
    # the monthly copies: 12 months (365 days)
    cutm=$(date -u -d '365 days ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-365d +%Y-%m-%dT%H:%M:%SZ)
    oldm=$(gh release list -R "$BACKUP_REPO" -L 200 --json tagName,createdAt -q ".[] | select(.tagName | startswith(\"waad-monthly-\")) | select(.createdAt < \"$cutm\") | .tagName" || true)
    m=0; for t in $oldm; do gh release delete "$t" -R "$BACKUP_REPO" --cleanup-tag -y >/dev/null && m=$((m+1)); done
    echo "monthly copies older than 12 months removed: $m"
    ;;
  get)
    tag=$(gh release list -R "$BACKUP_REPO" -L 50 --json tagName,createdAt -q '[.[] | select(.tagName | startswith("waad-backup-"))] | sort_by(.createdAt) | last | .tagName')
    [ -n "$tag" ] && [ "$tag" != "null" ] || { echo "::error::no backup in the private repository yet"; exit 1; }
    mkdir -p "$dir"; gh release download "$tag" -R "$BACKUP_REPO" -D "$dir" -p '*.enc'
    echo "downloaded: $(ls "$dir"/*.enc | wc -l | tr -d ' ') files of ${tag#waad-backup-}"
    ;;
  *) echo "usage: backup_store.sh put|get DIR"; exit 2 ;;
esac
