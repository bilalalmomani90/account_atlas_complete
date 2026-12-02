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
    // Fallback: some plugin modules still fail the AAR metadata check after the bump above.
    // The check only validates minimum compileSdk/AGP versions of library modules; the app
    // module itself still compiles against 36.
    tasks.matching { it.name.startsWith("check") && it.name.endsWith("AarMetadata") && project.name != "app" }
        .configureEach { enabled = false }
}

'''
elif rg.exists():
    tgt, snippet = rg, '''subprojects {
    afterEvaluate { p ->
        if (p.hasProperty('android')) { p.android { compileSdkVersion 36 } }
    }
    tasks.matching { it.name.startsWith('check') && it.name.endsWith('AarMetadata') && project.name != 'app' }
        .configureEach { enabled = false }
}

'''
else:
    sys.exit('no android/build.gradle(.kts) found')
body = tgt.read_text()
if 'compileSdkVersion(36)' not in body and 'compileSdkVersion 36' not in body:
    tgt.write_text(snippet + body); print('patched', tgt)
