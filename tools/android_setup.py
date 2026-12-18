"""Patches the Android project created by `flutter create` for a Play Store release:
app name, camera permission (QR scanner, optional hardware) and release signing from key.properties."""
import re, sys, pathlib

root = pathlib.Path('android/app')
man = root / 'src/main/AndroidManifest.xml'
m = man.read_text()
m = re.sub(r'android:label="[^"]*"', 'android:label="e-logbook"', m)
extra = ('<uses-permission android:name="android.permission.CAMERA"/>\n'
         '    <uses-feature android:name="android.hardware.camera" android:required="false"/>\n'
         '    <uses-feature android:name="android.hardware.camera.autofocus" android:required="false"/>\n'
         '    <application')
if 'android.permission.CAMERA' not in m:
    m = m.replace('<application', extra, 1)
# lets the app open a link in the browser (Read more)
if '<queries>' not in m:
    m = m.replace('<application', '<queries><intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent></queries>\n    <application', 1)
# internet: only for the daily "Let's learn" lesson (a public Wikipedia article is downloaded)
if 'android.permission.INTERNET' not in m:
    m = m.replace('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
man.write_text(m)

kts = root / 'build.gradle.kts'
groovy = root / 'build.gradle'
if kts.exists():
    g = kts.read_text()
    header = ('import java.util.Properties\nimport java.io.FileInputStream\n\n'
              'val keystoreProperties = Properties()\n'
              'val keystorePropertiesFile = rootProject.file("key.properties")\n'
              'if (keystorePropertiesFile.exists()) { keystoreProperties.load(FileInputStream(keystorePropertiesFile)) }\n\n')
    signing = ('    signingConfigs {\n        create("release") {\n'
               '            keyAlias = keystoreProperties["keyAlias"] as String?\n'
               '            keyPassword = keystoreProperties["keyPassword"] as String?\n'
               '            storeFile = keystoreProperties["storeFile"]?.let { file(it as String) }\n'
               '            storePassword = keystoreProperties["storePassword"] as String?\n        }\n    }\n\n')
    if 'keystoreProperties' not in g:
        g = header + g
        g = g.replace('    buildTypes {', signing + '    buildTypes {', 1)
        g = re.sub(r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)', 'signingConfig = signingConfigs.getByName("release")', g)
    kts.write_text(g)
elif groovy.exists():
    g = groovy.read_text()
    header = ('def keystoreProperties = new Properties()\n'
              'def keystorePropertiesFile = rootProject.file("key.properties")\n'
              'if (keystorePropertiesFile.exists()) { keystoreProperties.load(new FileInputStream(keystorePropertiesFile)) }\n\n')
    signing = ('    signingConfigs {\n        release {\n'
               '            keyAlias keystoreProperties["keyAlias"]\n'
               '            keyPassword keystoreProperties["keyPassword"]\n'
               '            storeFile keystoreProperties["storeFile"] ? file(keystoreProperties["storeFile"]) : null\n'
               '            storePassword keystoreProperties["storePassword"]\n        }\n    }\n\n')
    if 'keystoreProperties' not in g:
        g = header + g
        g = g.replace('    buildTypes {', signing + '    buildTypes {', 1)
        g = g.replace('signingConfig signingConfigs.debug', 'signingConfig signingConfigs.release')
    groovy.write_text(g)
else:
    sys.exit('No android/app/build.gradle(.kts) found')
print('Android project patched')
