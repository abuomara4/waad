#!/usr/bin/env bash
# Builds the Waad iPhone app (Capacitor shell around the live system) from this folder, on any Mac with Xcode and Node.
#
#   bash mobile/ios/build.sh                     # the system at its address in config/site.json
#   bash mobile/ios/build.sh --domain waad.sa --app-path /app/
#   bash mobile/ios/build.sh --sim               # + build for the iPhone simulator (Xcode → run, or the simulator tool)
#
# It works in $WAAD_IOS_DIR (default ~/waad-ios), outside the Desktop: iCloud's on-demand files break Xcode builds.
# What it sets, every time (Capacitor regenerates the native project, so nothing done by hand in Xcode survives):
#   app id, name and URL (capacitor.config.template.json), iOS 15 minimum, the permission texts (permissions.json),
#   the app icon (mobile/store/ios-icon-1024.png) and the launch screen with the logo (resources/splash-2732x2732.png).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
DOMAIN="$(python3 "$ROOT/tools/siteconf.py" get app_host)"; APP_PATH="$(python3 "$ROOT/tools/siteconf.py" get app_path)";   # config/site.json PKG="sa.waad.app"; SIM=0
while [ $# -gt 0 ]; do case "$1" in
  --domain) DOMAIN="$2"; shift 2;; --app-path) APP_PATH="$2"; shift 2;; --package) PKG="$2"; shift 2;; --sim) SIM=1; shift;;
  *) echo "unknown option $1"; exit 1;; esac; done
W="${WAAD_IOS_DIR:-$HOME/waad-ios}"; mkdir -p "$W/www"
echo "== working folder $W · https://$DOMAIN$APP_PATH"
cp "$HERE/package.json" "$W/package.json"; cp -R "$HERE/www/." "$W/www/"
sed -i '' "s#{{APP_URL}}#https://$DOMAIN$APP_PATH?src=app#g" "$W/www/index.html"   # the «no connection» page retries the system
python3 - "$HERE/capacitor.config.template.json" "$W/capacitor.config.json" "$DOMAIN" "$APP_PATH" "$PKG" <<'PY'
import json, sys
src, dst, dom, path, pkg = sys.argv[1:]
t = open(src, encoding='utf-8').read().replace('{{DOMAIN}}', dom).replace('{{APP_PATH}}', path).replace('{{PACKAGE_ID}}', pkg)
assert '{{' not in t; json.loads(t); open(dst, 'w', encoding='utf-8').write(t)
PY
cd "$W"
npm install --no-audit --no-fund --loglevel=error   # quick when nothing changed
if [ -d ios ]; then npx cap sync ios; else npx cap add ios --packagemanager SPM; fi
# iOS 15 minimum (the template's 14.0 is no longer supported by current Xcode)
sed -i '' 's/IPHONEOS_DEPLOYMENT_TARGET = 1[0-4]\.[0-9]*;/IPHONEOS_DEPLOYMENT_TARGET = 15.0;/g' ios/App/App.xcodeproj/project.pbxproj
# the permission texts the system needs (camera for attendance selfies and invoices, location at check-in, Face ID, photos)
python3 - "$HERE/permissions.json" ios/App/App/Info.plist "$DOMAIN" <<'PY'
import json, plistlib, sys
keys = json.load(open(sys.argv[1], encoding='utf-8')); p = sys.argv[2]
d = plistlib.load(open(p, 'rb')); d.update(keys); d.pop('NSAppTransportSecurity', None)   # no test-server exception in the app
# the system's domain is the app's own domain: WKWebView then lets its service worker keep the system on the phone
# (fast start after the first one, the offline screen works); goes with limitsNavigationsToAppBoundDomains in the config
d['WKAppBoundDomains'] = [sys.argv[3]]
plistlib.dump(d, open(p, 'wb'))
PY
cp "$ROOT/mobile/store/ios-icon-1024.png" ios/App/App/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png
for f in splash-2732x2732.png splash-2732x2732-1.png splash-2732x2732-2.png; do cp "$HERE/resources/splash-2732x2732.png" "ios/App/App/Assets.xcassets/Splash.imageset/$f"; done
echo "== native project ready: $W/ios/App/App.xcodeproj (open it with: cd $W && npx cap open ios)"
if [ "$SIM" = 1 ]; then
  (cd ios/App && xcodebuild -project App.xcodeproj -scheme App -sdk iphonesimulator -configuration Debug \
     -destination 'generic/platform=iOS Simulator' -derivedDataPath "$W/build" build | tail -3)
  echo "== simulator app: $W/build/Build/Products/Debug-iphonesimulator/App.app"
fi
