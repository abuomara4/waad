#!/usr/bin/env python3
"""python3 mobile/build_test.py — the phone apps' build files, without Xcode, Node or the Android SDK (runs in CI with the unit tests).
The first part of both build scripts is really run: a comment inside the variables line once swallowed PKG and SIM, and the build
stopped with «unbound variable» for weeks before anyone ran it."""
import json, os, plistlib, re, subprocess, sys, tempfile
M = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(M); n = 0
sys.path.insert(0, os.path.join(ROOT, 'tools')); sys.path.insert(0, M)
sys.path.insert(0, os.path.join(M, 'android'))
import siteconf, prepare, shots
def ok(c, m):
    global n
    if not c: sys.exit('FAIL ' + m)
    n += 1
def rd(*p): return open(os.path.join(*p), encoding='utf-8').read()
sc = siteconf.load()
for kind in ('ios', 'android'):
    sh = os.path.join(M, kind, 'build.sh'); ok(subprocess.run(['bash', '-n', sh]).returncode == 0, kind + ': the script parses')
    for args, dom, path, pkg in (([], sc['app_host'], sc['app_path'], 'sa.waad.app'), (['--domain', 'waad.example', '--app-path', '/app/', '--package', 'sa.test.app'], 'waad.example', '/app/', 'sa.test.app')):
        with tempfile.TemporaryDirectory() as w:
            r = subprocess.run(['bash', sh, '--check', *args], capture_output=True, text=True, env=dict(os.environ, WAAD_IOS_DIR=w))
            ok(r.returncode == 0 and '== check ok' in r.stdout and 'unbound' not in r.stderr, kind + ': the first part runs ' + r.stderr[-300:])
            c = json.loads(rd(w, 'capacitor.config.json'))
            ok(c['appId'] == pkg and c['server']['url'] == 'https://%s%s?src=app' % (dom, path) and c['server']['allowNavigation'] == [dom] and not c['server']['cleartext'], kind + ': address and id')
            ok('https://%s%s?src=app' % (dom, path) in rd(w, 'www', 'index.html') and '{{' not in rd(w, 'www', 'index.html'), kind + ': the no-connection page')
            pg = rd(w, 'www', 'index.html'); js = pg[pg.rindex('<script>') + 8:pg.rindex('</script>')]
            ok("addEventListener('online'" in js and 'visibilitychange' in js and "method: 'HEAD'" in js and 'setTimeout(ask, wait)' in js and 'setInterval' not in js and js.count('location.') == 1, kind + ': the no-connection page comes back by itself, asks before it leaves, and never on a fixed beat')
            sp = c['plugins']['SplashScreen']
            if kind == 'android': ok(c['android']['adjustMarginsForEdgeToEdge'] == 'disable' and sp['launchFadeOutDuration'] == 0 and c['android']['backgroundColor'] == prepare.NAVY == sp['backgroundColor'] and 'background:' + prepare.NAVY in pg, 'android: the app itself leaves the room for the bars, in one navy')
            else: ok('launchFadeOutDuration' not in sp, 'ios: the logo screen still fades')
            if kind == 'android': ok(('includePlugins' in c['android']) == (not os.path.exists(os.path.join(M, 'android', 'google-services.json'))), 'android: notifications only with Firebase')
    r = subprocess.run(['bash', sh, '--check', '--nonsense'], capture_output=True, text=True); ok(r.returncode == 1 and 'unknown option' in r.stdout, kind + ': an unknown option stops')
    ok(not re.search(r'^[^#\n]*;\s+#', rd(M, kind, 'build.sh'), re.M), kind + ': no comment in the middle of a line of commands')
# versions: the lock file is the package file's own
pj, lk = json.loads(rd(M, 'ios', 'package.json')), json.loads(rd(M, 'ios', 'package-lock.json'))
ok(lk['packages']['']['dependencies'] == pj['dependencies'] and all(re.fullmatch(r'\d+\.\d+\.\d+', v) for v in pj['dependencies'].values()), 'exact versions, the same in the lock file')
ok(all(v.get('resolved', 'https://registry.npmjs.org/').startswith('https://registry.npmjs.org/') and (k == '' or v.get('integrity')) for k, v in lk['packages'].items()), 'every package from npm, with its checksum')
ok(prepare.API >= 36, 'Android: the target Google Play asks for since 2026-08-31')
# privacy manifest and permission texts
pv = plistlib.loads(rd(M, 'ios', 'native', 'PrivacyInfo.xcprivacy').encode())
ok(pv['NSPrivacyTracking'] is False and pv['NSPrivacyTrackingDomains'] == [] and len(pv['NSPrivacyCollectedDataTypes']) >= 10 and all(not t['NSPrivacyCollectedDataTypeTracking'] for t in pv['NSPrivacyCollectedDataTypes']), 'privacy manifest: no tracking')
swift, java = rd(M, 'ios', 'native', 'AppDelegate.swift'), rd(M, 'android', 'native', 'WaadShellPlugin.java')
ok(not re.search(r'UserDefaults|systemUptime|mach_absolute_time|creationDate|modificationDate|volumeAvailableCapacity|activeInputModes', swift) or pv['NSPrivacyAccessedAPITypes'], 'a required-reason API needs a line in the privacy manifest')
pt = json.loads(rd(M, 'ios', 'permissions.json')); ok(set(pt) >= {'NSCameraUsageDescription', 'NSMicrophoneUsageDescription', 'NSLocationWhenInUseUsageDescription', 'NSFaceIDUsageDescription', 'NSPhotoLibraryUsageDescription', 'NSPhotoLibraryAddUsageDescription'} and all(len(v) > 20 for v in pt.values()), 'permission texts')
# the plugin: the page and both phones name the same methods
page = rd(ROOT, 'app', 'src', 'shell.js'); used = set(re.findall(r'\bsp\.(\w+)\(', page))
ok(used == set(re.findall(r'CAPPluginMethod\(name: "(\w+)"', swift)) == set(re.findall(r'@PluginMethod\s+public void (\w+)\(', java)), 'the same plugin methods in the page, the iPhone and Android: %s' % sorted(used))
ok('SceneDelegate' in swift and 'capacitorDidRegisterForRemoteNotifications' in swift, 'iPhone: scene life cycle, and the notifications token is passed on')
# the Android project, on a copy of what Capacitor generates (the parts prepare.py touches): only the system's own folder opens the app
with tempfile.TemporaryDirectory() as w:
    a = os.path.join(w, 'android'); mn = os.path.join(a, 'app', 'src', 'main')
    prepare.write(os.path.join(a, 'variables.gradle'), 'ext {\n    compileSdkVersion = 35\n    targetSdkVersion = 35\n}\n'); prepare.write(os.path.join(a, 'build.gradle'), "classpath 'com.android.tools.build:gradle:8.7.2'\n")
    prepare.write(os.path.join(a, 'app', 'build.gradle'), 'versionCode 1\nversionName "1.0"\n'); prepare.write(os.path.join(mn, 'res', 'values', 'styles.xml'), '<style name="AppTheme.NoActionBar">\n        <item name="android:background">@null</item>\n    </style>\n    <style name="AppTheme.NoActionBarLaunch">\n        <item name="android:background">@drawable/splash</item>\n    </style>\n')
    prepare.write(os.path.join(mn, 'AndroidManifest.xml'), '<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application android:allowBackup="true">\n<intent-filter>\n</intent-filter>\n</application>\n</manifest>')
    rs = prepare.resize; prepare.resize = lambda *x: None
    try: prepare.android(w, 'waad.example', '/app/', 'sa.waad.app'); prepare.android(w, 'waad.example', '/app/', 'sa.waad.app')
    finally: prepare.resize = rs
    import xml.dom.minidom; mf = rd(mn, 'AndroidManifest.xml'); xml.dom.minidom.parseString(mf)
    ok(mf.count('android:host="waad.example" android:pathPrefix="/app/"') == 1 and mf.count('android:host=') == 1, 'Android: only the system\'s folder opens the app, not the website or the admin site')
    ok('allowBackup="false"' in mf and mf.count('<queries>') == 1 and '= 36' in rd(a, 'variables.gradle'), 'Android: no cloud backup of the session, API 36')
    st, col = rd(mn, 'res', 'values', 'styles.xml'), rd(mn, 'res', 'values', 'waad.xml'); xml.dom.minidom.parseString(col); xml.dom.minidom.parseString('<r>%s</r>' % st)
    ok(st.count('"android:windowBackground">@color/waad_navy') == 1 and st.count('"windowSplashScreenBackground">@color/waad_navy') == 1 and st.count('windowLightStatusBar">false') == 2 and prepare.NAVY in col, 'Android: the window is navy with light icons from the first moment')
    ok(mf.count('android.permission.ACCESS_NETWORK_STATE"') == 1, 'Android: the page is told when the connection is back')
    ok('{{' not in rd(mn, 'java', 'sa', 'waad', 'app', 'MainActivity.java') and '{{' not in rd(mn, 'java', 'sa', 'waad', 'app', 'WaadShellPlugin.java'), 'Android: the native code is in place')
# the clock and the battery: strips and icons change in one place, in the colours of the page and of the logo screen
act, css = rd(M, 'android', 'native', 'MainActivity.java'), rd(ROOT, 'app', 'src', 'style.css')
cl = dict(re.findall(r'static final int (\w+) = 0xFF(\w{6});', act))
ok('#' + cl['NAVY'] == prepare.NAVY and '--bg:#' + cl['DARK'].lower() in css and ':root{' in css and '--bg:#' + cl['LIGHT'].lower() in css, 'Android: the colours of the strips are the page\'s own')
ok(all(x in act for x in ('SOFT_INPUT_ADJUST_RESIZE', 'Type.systemBars()', 'Type.displayCutout()', 'Type.ime()', 'WindowInsetsCompat.CONSUMED', 'onConfigurationChanged', 'getErrorUrl()')), 'Android: room for the bars, the camera hole and the keyboard; painted again after a rotation and on the no-connection page')
ok('.paint(dark ? MainActivity.DARK : MainActivity.LIGHT)' in java and 'setAppearanceLight' not in java, 'Android: the page\'s theme goes through the same place')
ok('setStatusBarStyle(.lightContent)' in swift and 'observe(\\.url)' in swift, 'iPhone: light clock on the logo screen and the no-connection page')
# the check of the emulator's pictures, on small made-up ones: (top edge, strip, icons, bottom)
def pic(edge, strip, icon, low, w=200, h=400): return lambda x, y: edge if y < 9 and edge else icon if y in (12, 13, 14) and (10 < x < 24 or w - 24 < x < w - 10) else strip if y < 20 else low if y > h - 12 else (90, 90, 90)
nv, wt, lt, bk = (19, 27, 46), (255, 255, 255), (245, 247, 251), (0, 0, 0)
ok(shots.bars(pic(None, nv, wt, nv), 200, 400, 'dark') == [] and shots.bars(pic(None, lt, (60, 60, 60), lt), 200, 400, 'light') == [], 'pictures: readable bars pass')
ok(len(shots.bars(pic(None, (250, 250, 250), wt, (250, 250, 250)), 200, 400)) == 2 and shots.bars(pic(bk, nv, wt, nv), 200, 400) and shots.bars(pic(None, nv, wt, wt), 200, 400) and shots.bars(pic(None, nv, wt, nv), 200, 400, 'light'), 'pictures: white on white, a black strip, a white bottom and the wrong theme are found')
ui = '<?xml version="1.0"?><hierarchy><node text="المظهر: ليلي" clickable="false" bounds="[0,0][9,9]"/><node text="" content-desc="المظهر: ليلي" clickable="true" bounds="[160,800][260,896]"/></hierarchy>UI hierchary dumped to: /dev/tty'
ok(shots.find(ui, 'المظهر') == (210, 848) and shots.has(ui, 'ليلي') and not shots.has(ui, 'رمز المنشأة'), 'pictures: the theme button is found on the screen')
wf = rd(ROOT, '.github', 'workflows', 'android.yml'); ok(all('bars %s ' % x in wf for x in re.findall(r'shot (\d-[\w-]+)', wf)) and '"$bad" = 0' in wf and '"$back" = 1' in wf, 'every picture is checked, and the return after a lost connection')
ok('public void load() { clear(); }' in java and 'func load() { try? FileManager.default.removeItem' in swift, 'the last file shown goes when the app starts')
ok('go.setPackage' in java, 'Android: our own links opened outside do not come back to the app')
# nothing secret in the folder
bad = [f for f in subprocess.run(['git', '-C', ROOT, 'ls-files', 'mobile'], capture_output=True, text=True).stdout.split() if re.search(r'\.(keystore|jks|p8|p12|mobileprovision)$|google-services\.json$', f)]
ok(not bad, 'no signing key or service file in the repository')
print('mobile build: %d passed' % n)
