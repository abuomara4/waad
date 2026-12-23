"""Tests for backup_store.sh (0340) with a fake «gh» on the PATH: no network, no GitHub."""
import os, subprocess, sys, tempfile, stat

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, 'backup_store.sh')
FAKE_GH = r'''#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"
case "$1 $2" in
  "api repos/"*) echo "$FAKE_PRIVATE" ;;
  "release view") [ -n "${FAKE_MONTH_HAS:-}" ] || exit 1 ;;
  "release create") ;;
  "release list") case "$*" in *waad-monthly-*) echo "${FAKE_OLDM:-}" ;; *) echo "${FAKE_OLD:-}" ;; esac ;;
  "release delete") ;;
  "release download") mkdir -p "$7"; : > "$7/db.sql.gz.enc" ;;
esac
'''
fails = 0
def ok(c, name):
    global fails
    print(('PASS  ' if c else 'FAIL  ') + name)
    if not c: fails += 1

def run(mode, env_extra, files=('db.sql.gz.enc',)):
    t = tempfile.mkdtemp(); bin_ = os.path.join(t, 'bin'); os.makedirs(bin_); d = os.path.join(t, 'backup'); os.makedirs(d)
    for f in files: open(os.path.join(d, f), 'w').write('x')
    gh = os.path.join(bin_, 'gh'); open(gh, 'w').write(FAKE_GH); os.chmod(gh, os.stat(gh).st_mode | stat.S_IEXEC)
    log = os.path.join(t, 'gh.log'); open(log, 'w').close()
    env = dict(os.environ, PATH=bin_ + os.pathsep + os.environ['PATH'], GH_LOG=log); env.pop('BACKUP_REPO', None); env.pop('GH_TOKEN', None); env.update(env_extra)
    r = subprocess.run(['bash', SCRIPT, mode, d if mode == 'put' else os.path.join(t, 'bk')], env=env, capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr, open(log).read()

rc, out, log = run('put', {})
ok(rc == 3 and 'public repository' in out and log == '', 'not configured: exit 3 (the caller keeps the artifact), with a warning, nothing sent')
rc, out, log = run('get', {})
ok(rc == 3 and log == '', 'not configured: get says so with exit 3')
rc, out, log = run('put', {'BACKUP_REPO': 'someone/backups', 'GH_TOKEN': 't', 'FAKE_PRIVATE': 'false'})
ok(rc == 1 and 'release create' not in log and 'refused' in out, 'a public repository is refused: nothing uploaded')
rc, out, log = run('put', {'BACKUP_REPO': 'someone/backups', 'GH_TOKEN': 't', 'FAKE_PRIVATE': 'true', 'FAKE_OLD': 'waad-backup-20200101-000000'})
ok(rc == 0 and 'release create waad-backup-' in log and 'release delete waad-backup-20200101-000000' in log and 'someone/backups' not in out.replace('::add-mask::someone/backups', ''),
   'a private repository: uploaded as a release, copies older than 30 days removed, the name never printed')
rc, out, log = run('get', {'BACKUP_REPO': 'someone/backups', 'GH_TOKEN': 't', 'FAKE_PRIVATE': 'true', 'FAKE_OLD': 'waad-backup-20261222-020000'})
ok(rc == 0 and 'release download waad-backup-20261222-020000' in log and 'downloaded: 1 files' in out, 'get: the newest copy is downloaded')
rc, out, log = run('put', {'BACKUP_REPO': 'someone/backups', 'GH_TOKEN': 't', 'FAKE_PRIVATE': 'true', 'MONTHLY': '1', 'FAKE_OLDM': 'waad-monthly-202401'})
ok(rc == 0 and 'release create waad-monthly-' in log and 'kept for 12 months' in out and 'release delete waad-monthly-202401' in log,
   'monthly (0343): the first full copy of a month is kept again for 12 months; older monthly copies removed')
rc, out, log = run('put', {'BACKUP_REPO': 'someone/backups', 'GH_TOKEN': 't', 'FAKE_PRIVATE': 'true', 'MONTHLY': '1', 'FAKE_MONTH_HAS': '1'})
ok(rc == 0 and 'release create waad-monthly-' not in log and 'already kept' in out, 'monthly (0343): only once a month')
rc, out, log = run('put', {'BACKUP_REPO': 'someone/backups', 'GH_TOKEN': 't', 'FAKE_PRIVATE': 'true'})
ok(rc == 0 and 'release create waad-monthly-' not in log and 'release view' not in log, 'monthly (0343): a database-only 6-hour copy is never the monthly one')
print('%d failed' % fails); sys.exit(1 if fails else 0)
