"""Run after `flutter create`: target/compile API 36 (Google Play rule since 2026-08-31).
Handles groovy and kotlin DSL. Fails loudly if no pattern matched, so CI shows it."""
import re, pathlib, sys
root = pathlib.Path('android/app')
f = next((p for p in (root/'build.gradle.kts', root/'build.gradle') if p.exists()), None)
if not f: sys.exit('no android/app/build.gradle(.kts) found')
s = f.read_text(); orig = s
s = re.sub(r'targetSdk(Version)?\s*=?\s*flutter\.targetSdkVersion', 'targetSdk = 36', s)
s = re.sub(r'compileSdk(Version)?\s*=?\s*flutter\.compileSdkVersion', 'compileSdk = 36', s)
if s == orig: sys.exit('no target/compile SDK pattern matched: patch manually')
# Android 7.0+ (API 24): needed by the secure-storage plugin family and covers nearly all devices.
# Best effort: if the template already pins minSdk differently nothing is changed.
s = re.sub(r'minSdk(Version)?\s*=?\s*flutter\.minSdkVersion', 'minSdk = 24', s)
f.write_text(s); print('patched', f)

# Plugin modules (file_picker, ...) may be compiled against an older API than their own
# AndroidX dependencies demand; the AAR metadata check then fails the build. Force one
# compileSdk on every Android subproject. Inserted at the TOP of the root build file so it
# registers before the template's `evaluationDependsOn(":app")` block.
rootdir = pathlib.Path('android')
rk, rg = rootdir/'build.gradle.kts', rootdir/'build.gradle'
if rk.exists():
    tgt, snippet = rk, '''subprojects {
    afterEvaluate {
        if (project.extensions.findByName("android") != null) {
            configure<com.android.build.gradle.BaseExtension> { compileSdkVersion(36) }
        }
    }
}

'''
elif rg.exists():
    tgt, snippet = rg, '''subprojects {
    afterEvaluate { p ->
        if (p.hasProperty('android')) { p.android { compileSdkVersion 36 } }
    }
}

'''
else:
    sys.exit('no android/build.gradle(.kts) found')
body = tgt.read_text()
if 'compileSdkVersion(36)' not in body and 'compileSdkVersion 36' not in body:
    tgt.write_text(snippet + body); print('patched', tgt)


# Manifest: the main template has NO INTERNET permission (only debug/profile get it), so a
# release APK could not reach GitHub/Supabase/Firebase. Also: CAMERA (QR scan), cleartext HTTP
# (direct same-network sync talks to http://192.168.x.x), and https/http VIEW queries (open links).
mf = pathlib.Path('android/app/src/main/AndroidManifest.xml')
if not mf.exists():
    sys.exit('no AndroidManifest.xml found')
m = mf.read_text()
perms = ''
for p in ('INTERNET', 'CAMERA'):
    if 'android.permission.%s' % p not in m:
        perms += '    <uses-permission android:name="android.permission.%s"/>\n' % p
if perms:
    m, n = re.subn(r'(<manifest[^>]*>\s*\n)', lambda x: x.group(1) + perms, m, count=1)
    if n != 1: sys.exit('manifest tag not found')
if 'usesCleartextTraffic' not in m:
    m, n = re.subn(r'<application', '<application android:usesCleartextTraffic="true"', m, count=1)
    if n != 1: sys.exit('application tag not found')
q = ('        <intent><action android:name="android.intent.action.VIEW"/><category android:name="android.intent.category.BROWSABLE"/><data android:scheme="https"/></intent>\n'
     '        <intent><action android:name="android.intent.action.VIEW"/><category android:name="android.intent.category.BROWSABLE"/><data android:scheme="http"/></intent>\n')
if 'android:scheme="https"' not in m:
    if '</queries>' in m:
        m = m.replace('</queries>', q + '    </queries>', 1)
    else:
        m = m.replace('<application', '<queries>\n' + q + '    </queries>\n    <application', 1)
mf.write_text(m); print('patched', mf)
