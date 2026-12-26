#!/usr/bin/env bash
# Builds the Waad Android app (the same Capacitor project as the iPhone one: mobile/ios/package.json + config template).
#
#   bash mobile/android/build.sh                    # the system at its address in config/site.json
#   bash mobile/android/build.sh --domain waad.sa --app-path /app/
#   bash mobile/android/build.sh --check            # only the first part (options and config files), for mobile/build_test.py
#
# Output: a debug APK to try on a phone or the emulator ($W/android/app/build/outputs/apk/debug/app-debug.apk).
# .github/workflows/android.yml runs it on GitHub's machine, which has Java 21 and the Android SDK (platform 36) already.
# The store build (signed AAB) is made in Android Studio or with the release keystore; never commit signing keys.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
# one variable per line, comments on their own line
DOMAIN="$(python3 "$ROOT/tools/siteconf.py" get app_host)"
APP_PATH="$(python3 "$ROOT/tools/siteconf.py" get app_path)"
PKG="sa.waad.app"
CHECK=0
while [ $# -gt 0 ]; do case "$1" in
  --domain) DOMAIN="$2"; shift 2;; --app-path) APP_PATH="$2"; shift 2;; --package) PKG="$2"; shift 2;; --check) CHECK=1; shift;;
  *) echo "unknown option $1"; exit 1;; esac; done
W="${WAAD_IOS_DIR:-$HOME/waad-ios}"; mkdir -p "$W"
echo "== working folder $W · https://$DOMAIN$APP_PATH · $PKG"
python3 "$ROOT/mobile/prepare.py" config "$W" "$DOMAIN" "$APP_PATH" "$PKG" android
if [ "$CHECK" = 1 ]; then echo "== check ok"; exit 0; fi
if [ -z "${JAVA_HOME:-}" ]; then JAVA_HOME="$(/usr/libexec/java_home -v 21 2>/dev/null || echo /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home)"; fi
export JAVA_HOME
export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
cd "$W"
npm ci --no-audit --no-fund --loglevel=error   # exactly the versions in package-lock.json
if [ -d android ]; then npx cap sync android; else npx cap add android; fi
python3 "$ROOT/mobile/prepare.py" android "$W" "$DOMAIN" "$APP_PATH" "$PKG"
(cd android && ./gradlew -q assembleDebug)
echo "== APK: $W/android/app/build/outputs/apk/debug/app-debug.apk"
