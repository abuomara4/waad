#!/usr/bin/env python3
"""The steps ios/build.sh and android/build.sh share: fills the config, then sets everything in the native project that Capacitor
generates (so nothing is ever done by hand in Xcode or Android Studio). Works on macOS and on a Linux runner.

  prepare.py config  WORK DOMAIN APP_PATH PACKAGE ios|android     package files, the «no connection» page, capacitor.config.json
  prepare.py ios     WORK DOMAIN PACKAGE                          the Xcode project in WORK/ios
  prepare.py android WORK DOMAIN APP_PATH PACKAGE                      the Android project in WORK/android"""
import json, os, plistlib, re, shutil, subprocess, sys
M = os.path.dirname(os.path.abspath(__file__)); IOS = os.path.join(M, 'ios'); AND = os.path.join(M, 'android')
VERSION, BUILD = '1.0.0', 1     # the shell's own version: raise BUILD for every upload to a store
API = 36                        # Google Play, new apps and updates from 2026-08-31: https://support.google.com/googleplay/android-developer/answer/11926878
AGP = '8.9.1'                   # the first Android Gradle plugin made for API 36 (works with the Gradle Capacitor 7 brings)
ANDROID_PLUGINS = ['@capacitor/app', '@capacitor/splash-screen', '@capacitor/camera', '@capgo/capacitor-native-biometric']   # without notifications
NAVY = '#131B2E'                # the logo screen, the no-connection page and the strips behind the clock and the buttons until the page says its theme
PERMS = ['CAMERA', 'RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS', 'ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION', 'POST_NOTIFICATIONS', 'USE_BIOMETRIC',
         'ACCESS_NETWORK_STATE']   # the last one: without it a web view never says «online» (no question to the user)

def read(p): return open(p, encoding='utf-8').read()
def write(p, s): os.makedirs(os.path.dirname(p), exist_ok=True); open(p, 'w', encoding='utf-8').write(s)
def once(s, old, new, what):
    """replaces `old`, which must be there: a changed Capacitor template stops the build instead of leaving something out"""
    if new in s: return s
    if old not in s: sys.exit('prepare.py: %s: the generated project changed, look for: %s' % (what, old[:80]))
    return s.replace(old, new, 1)

def config(w, dom, path, pkg, kind):
    if not re.fullmatch(r'[a-z0-9.-]+', dom) or not re.fullmatch(r'/([A-Za-z0-9._~-]+/)*', path): sys.exit('bad address: %s %s' % (dom, path))
    if not re.fullmatch(r'[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+', pkg): sys.exit('package id like sa.waad.app')
    os.makedirs(os.path.join(w, 'www'), exist_ok=True)
    for f in ('package.json', 'package-lock.json'): shutil.copy(os.path.join(IOS, f), os.path.join(w, f))
    write(os.path.join(w, 'www', 'index.html'), read(os.path.join(IOS, 'www', 'index.html')).replace('{{APP_URL}}', 'https://%s%s?src=app' % (dom, path)))
    t = read(os.path.join(IOS, 'capacitor.config.template.json'))
    for k, v in (('{{DOMAIN}}', dom), ('{{APP_PATH}}', path), ('{{PACKAGE_ID}}', pkg)): t = t.replace(k, v)
    assert '{{' not in t
    c = json.loads(t)
    if kind == 'android':
        # disable: MainActivity.java leaves the room for the clock, the buttons and the keyboard, and colours it
        c['android'] = {'backgroundColor': NAVY, 'allowMixedContent': False, 'adjustMarginsForEdgeToEdge': 'disable'}
        # a fading logo screen puts the theme's own clock colour and window settings back when it ends, over what the page asked for
        c['plugins']['SplashScreen']['launchFadeOutDuration'] = 0
        # notifications need Firebase (android/google-services.json, never committed); without it that add-on would crash the app, so it is left out
        if not os.path.exists(os.path.join(AND, 'google-services.json')): c['android']['includePlugins'] = ANDROID_PLUGINS
    write(os.path.join(w, 'capacitor.config.json'), json.dumps(c, ensure_ascii=False, indent=2))

def ios(w, dom, pkg):
    app = os.path.join(w, 'ios', 'App', 'App'); pj = os.path.join(w, 'ios', 'App', 'App.xcodeproj', 'project.pbxproj')
    s = read(pj)
    s = re.sub(r'IPHONEOS_DEPLOYMENT_TARGET = 1[0-4]\.[0-9]*;', 'IPHONEOS_DEPLOYMENT_TARGET = 15.0;', s)   # iOS 15 at least
    s = re.sub(r'MARKETING_VERSION = [^;]*;', 'MARKETING_VERSION = %s;' % VERSION, s); s = re.sub(r'CURRENT_PROJECT_VERSION = [^;]*;', 'CURRENT_PROJECT_VERSION = %d;' % BUILD, s)
    # the privacy manifest goes into the app's resources
    fr, bf = '57AAD0000000000000000001', '57AAD0000000000000000002'
    if fr not in s:
        s = once(s, '/* End PBXBuildFile section */', '\t\t%s /* PrivacyInfo.xcprivacy in Resources */ = {isa = PBXBuildFile; fileRef = %s /* PrivacyInfo.xcprivacy */; };\n/* End PBXBuildFile section */' % (bf, fr), 'project')
        s = once(s, '/* End PBXFileReference section */', '\t\t%s /* PrivacyInfo.xcprivacy */ = {isa = PBXFileReference; lastKnownFileType = text.xml; path = PrivacyInfo.xcprivacy; sourceTree = "<group>"; };\n/* End PBXFileReference section */' % fr, 'project')
        s = once(s, '504EC3131FED79650016851F /* Info.plist */,\n', '504EC3131FED79650016851F /* Info.plist */,\n\t\t\t\t%s /* PrivacyInfo.xcprivacy */,\n' % fr, 'project group')
        s = once(s, '/* config.xml in Resources */,\n', '/* config.xml in Resources */,\n\t\t\t\t%s /* PrivacyInfo.xcprivacy in Resources */,\n' % bf, 'project resources')
    write(pj, s)
    shutil.copy(os.path.join(IOS, 'native', 'PrivacyInfo.xcprivacy'), app); shutil.copy(os.path.join(IOS, 'native', 'AppDelegate.swift'), app)
    sb = os.path.join(app, 'Base.lproj', 'Main.storyboard')
    write(sb, once(read(sb), 'customClass="CAPBridgeViewController" customModule="Capacitor"', 'customClass="WaadViewController" customModule="App" customModuleProvider="target"', 'Main.storyboard'))
    p = os.path.join(app, 'Info.plist'); d = plistlib.load(open(p, 'rb')); d.update(json.loads(read(os.path.join(IOS, 'permissions.json'))))
    d.pop('NSAppTransportSecurity', None)   # no test-server exception in the app
    # the system's domain is the app's own: WKWebView then lets its service worker keep the system on the phone (fast start, offline
    # screen); goes with limitsNavigationsToAppBoundDomains in the config
    d['WKAppBoundDomains'] = [dom]
    d['UIApplicationSceneManifest'] = {'UIApplicationSupportsMultipleScenes': False, 'UISceneConfigurations': {'UIWindowSceneSessionRoleApplication': [
        {'UISceneConfigurationName': 'Default Configuration', 'UISceneDelegateClassName': '$(PRODUCT_MODULE_NAME).SceneDelegate', 'UISceneStoryboardFile': 'Main'}]}}
    d['CFBundleURLTypes'] = [{'CFBundleURLName': pkg, 'CFBundleURLSchemes': [pkg]}]   # sa.waad.app://open#/requests
    d['CFBundleDevelopmentRegion'] = 'ar'; d['CFBundleLocalizations'] = ['ar', 'en']   # the phone's own sheets (photos, files) in the phone's language
    d['UIRequiredDeviceCapabilities'] = ['arm64']; d['ITSAppUsesNonExemptEncryption'] = False   # only the phone's own HTTPS
    plistlib.dump(d, open(p, 'wb'))
    shutil.copy(os.path.join(M, 'store', 'ios-icon-1024.png'), os.path.join(app, 'Assets.xcassets', 'AppIcon.appiconset', 'AppIcon-512@2x.png'))
    for f in ('', '-1', '-2'): shutil.copy(os.path.join(IOS, 'resources', 'splash-2732x2732.png'), os.path.join(app, 'Assets.xcassets', 'Splash.imageset', 'splash-2732x2732%s.png' % f))

def resize(src, n, dst):
    if shutil.which('sips'): subprocess.run(['sips', '-z', str(n), str(n), src, '--out', dst], check=True, stdout=subprocess.DEVNULL)
    else:
        from PIL import Image
        Image.open(src).convert('RGB').resize((n, n), Image.LANCZOS).save(dst)

def android(w, dom, path, pkg):
    a = os.path.join(w, 'android'); main = os.path.join(a, 'app', 'src', 'main'); res = os.path.join(main, 'res')
    v = os.path.join(a, 'variables.gradle'); s = read(v)
    for k in ('compileSdkVersion', 'targetSdkVersion'):
        s, n = re.subn(k + r' = \d+', '%s = %d' % (k, API), s)
        if n != 1: sys.exit('prepare.py: variables.gradle has no ' + k)
    write(v, s)
    g = os.path.join(a, 'build.gradle'); s, n = re.subn(r"com\.android\.tools\.build:gradle:[\d.]+", 'com.android.tools.build:gradle:' + AGP, read(g))
    if n != 1: sys.exit('prepare.py: build.gradle has no Android Gradle plugin line')
    write(g, s)
    g = os.path.join(a, 'app', 'build.gradle'); s = re.sub(r'versionCode \d+', 'versionCode %d' % BUILD, read(g)); write(g, re.sub(r'versionName "[^"]*"', 'versionName "%s"' % VERSION, s))
    src = os.path.join(main, 'java', *pkg.split('.'))
    for f in ('MainActivity.java', 'WaadShellPlugin.java'): write(os.path.join(src, f), read(os.path.join(AND, 'native', f)).replace('{{PACKAGE_ID}}', pkg))
    gs, to = os.path.join(AND, 'google-services.json'), os.path.join(a, 'app', 'google-services.json')
    if os.path.exists(gs): shutil.copy(gs, to)
    elif os.path.exists(to): os.remove(to)
    # permissions; the phone's hardware is optional (a tablet without a camera can still install the app); no copy of the session in a cloud backup
    p = os.path.join(main, 'AndroidManifest.xml'); s = read(p)
    for x in PERMS:
        if 'android.permission.' + x + '"' not in s: s = once(s, '</manifest>', '    <uses-permission android:name="android.permission.%s" />\n</manifest>' % x, 'manifest')
    for x in ('camera', 'microphone', 'location', 'location.gps'):
        if 'android.hardware.' + x + '"' not in s: s = once(s, '</manifest>', '    <uses-feature android:name="android.hardware.%s" android:required="false" />\n</manifest>' % x, 'manifest')
    if '<queries>' not in s:   # openOutside looks up the phone's browser by name, so our own links do not come back to the app
        s = once(s, '</manifest>', '    <queries>\n        <intent>\n            <action android:name="android.intent.action.VIEW" />\n            <category android:name="android.intent.category.BROWSABLE" />\n            <data android:scheme="https" />\n        </intent>\n    </queries>\n</manifest>', 'manifest')
    s = once(s, 'android:allowBackup="true"', 'android:allowBackup="false"', 'manifest')
    if 'android:scheme="%s"' % pkg not in s:
        link = '\n            <intent-filter>\n                <action android:name="android.intent.action.VIEW" />\n                <category android:name="android.intent.category.DEFAULT" />\n                <category android:name="android.intent.category.BROWSABLE" />\n                <data android:scheme="%s" />\n            </intent-filter>\n' % pkg
        if not dom.endswith('github.io'):   # the system's own links open the app once the ownership file is on the domain (setup.py --sha256)
            link += '            <intent-filter android:autoVerify="true">\n                <action android:name="android.intent.action.VIEW" />\n                <category android:name="android.intent.category.DEFAULT" />\n                <category android:name="android.intent.category.BROWSABLE" />\n                <data android:scheme="https" android:host="%s" android:pathPrefix="%s" />\n            </intent-filter>\n' % (dom, path)   # the system only: the website and the admin site stay in the browser
        s = once(s, '</intent-filter>\n', '</intent-filter>\n' + link, 'manifest')
    write(p, s)
    # the icon at every density (the adaptive icon xml is dropped so these are used as they are), the launch pictures, Android 12's own launch screen
    shutil.rmtree(os.path.join(res, 'mipmap-anydpi-v26'), ignore_errors=True)
    for n, px in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):
        os.makedirs(os.path.join(res, 'mipmap-' + n), exist_ok=True)
        for f in ('ic_launcher', 'ic_launcher_round', 'ic_launcher_foreground'): resize(os.path.join(M, 'store', 'ios-icon-1024.png'), px, os.path.join(res, 'mipmap-' + n, f + '.png'))
    for d in sorted(os.listdir(res)):
        if d.startswith('drawable') and os.path.exists(os.path.join(res, d, 'splash.png')): shutil.copy(os.path.join(IOS, 'resources', 'splash-2732x2732.png'), os.path.join(res, d, 'splash.png'))
    p = os.path.join(res, 'values', 'styles.xml'); s = read(p)
    if 'windowSplashScreenBackground' not in s:
        s = once(s, '<item name="android:background">@drawable/splash</item>\n', '<item name="android:background">@drawable/splash</item>\n        <item name="windowSplashScreenBackground">@color/waad_navy</item>\n'
                 '        <item name="windowSplashScreenAnimatedIcon">@mipmap/ic_launcher_foreground</item>\n        <item name="postSplashScreenTheme">@style/AppTheme.NoActionBar</item>\n        <item name="android:windowLightStatusBar">false</item>\n', 'styles')
    # the window behind the page: navy from the first moment (the template's is white on a light phone, under white icons)
    s = once(s, '<item name="android:background">@null</item>\n', '<item name="android:background">@null</item>\n        <item name="android:windowBackground">@color/waad_navy</item>\n        <item name="android:windowLightStatusBar">false</item>\n', 'styles')
    write(os.path.join(res, 'values', 'waad.xml'), '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="waad_navy">%s</color>\n</resources>\n' % NAVY)
    write(p, s)

if __name__ == '__main__':
    a = sys.argv[1:]
    if a[:1] == ['config'] and len(a) == 6 and a[5] in ('ios', 'android'): config(*a[1:])
    elif a[:1] == ['ios'] and len(a) == 4: ios(*a[1:])
    elif a[:1] == ['android'] and len(a) == 5: android(*a[1:])
    else: sys.exit(__doc__)
