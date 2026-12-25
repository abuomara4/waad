#!/usr/bin/env bash
# Builds the Waad iPhone app (Capacitor shell around the live system) from this folder, on any Mac with Xcode and Node.
#
#   bash mobile/ios/build.sh                     # the system at its address in config/site.json
#   bash mobile/ios/build.sh --domain waad.sa --app-path /app/
#   bash mobile/ios/build.sh --sim               # + build for the iPhone simulator (Xcode → run, or the simulator tool)
#   bash mobile/ios/build.sh --check             # only the first part (options and config files), for mobile/build_test.py
#
# It works in $WAAD_IOS_DIR (default ~/waad-ios), outside the Desktop: iCloud's on-demand files break Xcode builds.
# Capacitor regenerates the native project, so everything Waad needs in it is set again each time by mobile/prepare.py:
# app id, name, address, iOS 15, permission texts, native code (native/), privacy manifest, icon and launch screen.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
# the address comes from config/site.json; one variable per line, comments on their own line (a comment once swallowed PKG and SIM)
DOMAIN="$(python3 "$ROOT/tools/siteconf.py" get app_host)"
APP_PATH="$(python3 "$ROOT/tools/siteconf.py" get app_path)"
PKG="sa.waad.app"
SIM=0
CHECK=0
while [ $# -gt 0 ]; do case "$1" in
  --domain) DOMAIN="$2"; shift 2;; --app-path) APP_PATH="$2"; shift 2;; --package) PKG="$2"; shift 2;; --sim) SIM=1; shift;; --check) CHECK=1; shift;;
  *) echo "unknown option $1"; exit 1;; esac; done
W="${WAAD_IOS_DIR:-$HOME/waad-ios}"; mkdir -p "$W"
echo "== working folder $W · https://$DOMAIN$APP_PATH · $PKG · simulator $SIM"
python3 "$ROOT/mobile/prepare.py" config "$W" "$DOMAIN" "$APP_PATH" "$PKG" ios
if [ "$CHECK" = 1 ]; then echo "== check ok"; exit 0; fi
cd "$W"
npm ci --no-audit --no-fund --loglevel=error   # exactly the versions in package-lock.json
if [ -d ios ]; then npx cap sync ios; else npx cap add ios --packagemanager SPM; fi
python3 "$ROOT/mobile/prepare.py" ios "$W" "$DOMAIN" "$PKG"
echo "== native project ready: $W/ios/App/App.xcodeproj (open it with: cd $W && npx cap open ios)"
if [ "$SIM" = 1 ]; then
  (cd ios/App && xcodebuild -project App.xcodeproj -scheme App -sdk iphonesimulator -configuration Debug \
     -destination 'generic/platform=iOS Simulator' -derivedDataPath "$W/build" build | tail -3)
  echo "== simulator app: $W/build/Build/Products/Debug-iphonesimulator/App.app"
fi
