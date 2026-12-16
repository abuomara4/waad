#!/usr/bin/env bash
# Builds the Waad Android app (the same Capacitor project as the iPhone one: mobile/ios/package.json + config template).
#
#   bash mobile/android/build.sh                    # the system at its address in config/site.json
#   bash mobile/android/build.sh --domain waad.sa --app-path /app/
#
# Output: a debug APK to try on a phone or the emulator ($W/android/app/build/outputs/apk/debug/app-debug.apk).
# The store build (signed AAB) is made in Android Studio or with the release keystore — never commit signing keys.
# Needs Java 21 (brew install openjdk@21) and the Android SDK (brew install --cask android-commandlinetools, then
# sdkmanager "platform-tools" "platforms;android-35" "build-tools;35.0.0").
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"; IOS="$ROOT/mobile/ios"
DOMAIN="$(python3 "$ROOT/tools/siteconf.py" get app_host)"; APP_PATH="$(python3 "$ROOT/tools/siteconf.py" get app_path)";   # config/site.json PKG="sa.waad.app"
while [ $# -gt 0 ]; do case "$1" in
  --domain) DOMAIN="$2"; shift 2;; --app-path) APP_PATH="$2"; shift 2;; --package) PKG="$2"; shift 2;;
  *) echo "unknown option $1"; exit 1;; esac; done
export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 21 2>/dev/null || echo /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home)}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
W="${WAAD_IOS_DIR:-$HOME/waad-ios}"; mkdir -p "$W/www"
echo "== working folder $W · https://$DOMAIN$APP_PATH · Java $JAVA_HOME"
cp "$IOS/package.json" "$W/package.json"; cp -R "$IOS/www/." "$W/www/"
sed -i '' "s#{{APP_URL}}#https://$DOMAIN$APP_PATH?src=app#g" "$W/www/index.html"   # the «no connection» page retries the system
python3 - "$IOS/capacitor.config.template.json" "$W/capacitor.config.json" "$DOMAIN" "$APP_PATH" "$PKG" <<'PY'
import json, sys
src, dst, dom, path, pkg = sys.argv[1:]
t = open(src, encoding='utf-8').read().replace('{{DOMAIN}}', dom).replace('{{APP_PATH}}', path).replace('{{PACKAGE_ID}}', pkg)
c = json.loads(t); c['android'] = {'backgroundColor': '#131B2E', 'allowMixedContent': False}
import os
# Android notifications need Firebase (mobile/android/google-services.json, from the Firebase console; never committed);
# without it the notifications add-on is left out of the Android app so it cannot crash, and the app uses the rest
if not os.path.exists(os.path.join(os.path.dirname(src), '..', 'android', 'google-services.json')):
    c['android']['includePlugins'] = ['@capacitor/app', '@capacitor/splash-screen', '@capacitor/camera', '@capgo/capacitor-native-biometric']
open(dst, 'w', encoding='utf-8').write(json.dumps(c, ensure_ascii=False, indent=2))
PY
cd "$W"
npm install --no-audit --no-fund --loglevel=error
if [ -d android ]; then npx cap sync android; else npx cap add android; fi
[ -f "$HERE/google-services.json" ] && cp "$HERE/google-services.json" android/app/google-services.json || rm -f android/app/google-services.json
RES=android/app/src/main/res
# the app icon at every density (the adaptive icon xml is dropped so these are used as they are)
rm -rf "$RES/mipmap-anydpi-v26"
for d in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do n=${d%%:*}; s=${d##*:}; mkdir -p "$RES/mipmap-$n"
  for f in ic_launcher ic_launcher_round ic_launcher_foreground; do sips -z $s $s "$ROOT/mobile/store/ios-icon-1024.png" --out "$RES/mipmap-$n/$f.png" >/dev/null; done; done
# the launch screen: the logo on navy, as on the iPhone
for d in "$RES"/drawable*; do [ -f "$d/splash.png" ] && cp "$IOS/resources/splash-2732x2732.png" "$d/splash.png"; done
# permissions the system uses: camera (attendance photo, invoices), location (check-in), notifications (Android 13+), biometrics
python3 - android/app/src/main/AndroidManifest.xml <<'PY'
import sys, re
p = sys.argv[1]; s = open(p, encoding='utf-8').read()
for perm in ['android.permission.CAMERA', 'android.permission.ACCESS_FINE_LOCATION', 'android.permission.ACCESS_COARSE_LOCATION', 'android.permission.POST_NOTIFICATIONS', 'android.permission.USE_BIOMETRIC']:
    if perm not in s: s = s.replace('</manifest>', '    <uses-permission android:name="%s" />\n</manifest>' % perm)
open(p, 'w', encoding='utf-8').write(s)
PY
# Android 12+ draws its own launch screen from the theme: navy with the icon, like the iPhone
python3 - android/app/src/main/res/values/styles.xml <<'PY'
import sys
p = sys.argv[1]; s = open(p, encoding='utf-8').read()
if 'windowSplashScreenBackground' not in s:
    s = s.replace('<item name="android:background">@drawable/splash</item>\n    </style>',
                  '<item name="android:background">@drawable/splash</item>\n        <item name="windowSplashScreenBackground">#131B2E</item>\n'
                  '        <item name="windowSplashScreenAnimatedIcon">@mipmap/ic_launcher_foreground</item>\n        <item name="postSplashScreenTheme">@style/AppTheme.NoActionBar</item>\n    </style>')
open(p, 'w', encoding='utf-8').write(s)
PY
(cd android && ./gradlew -q assembleDebug)
echo "== APK: $W/android/app/build/outputs/apk/debug/app-debug.apk"
