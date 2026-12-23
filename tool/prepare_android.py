"""Changes the android folder made by `flutter create`: app name, internet, links, build versions."""
import pathlib, re

m = pathlib.Path('android/app/src/main/AndroidManifest.xml')
s = m.read_text()
s = re.sub(r'android:label="[^"]*"', 'android:label="RexolveX"', s, count=1)
if 'android.permission.INTERNET' not in s:
    s = s.replace('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
if 'android:scheme="https"' not in s:
    intents = ''.join(
        f'\n        <intent><action android:name="android.intent.action.{a}"/><data android:scheme="{x}"/></intent>'
        for a, x in (('VIEW', 'https'), ('DIAL', 'tel'), ('SENDTO', 'mailto')))
    assert '<queries>' in s
    s = s.replace('<queries>', '<queries>' + intents, 1)
if 'pk.rexolvex.app' not in s:
    # Google sign in comes back to the app through this link.
    assert '</activity>' in s
    s = s.replace('</activity>', """    <meta-data android:name="flutter_deeplinking_enabled" android:value="false"/>
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="pk.rexolvex.app" android:host="login-callback"/>
            </intent-filter>
        </activity>""", 1)
m.write_text(s)

g = pathlib.Path('android/app/build.gradle')
s = g.read_text()
s = re.sub(r'compileSdk = .*', 'compileSdk = 35', s)
s = re.sub(r'ndkVersion = .*', 'ndkVersion = "27.0.12077973"', s)
s = s.replace('JavaVersion.VERSION_1_8', 'JavaVersion.VERSION_17')
g.write_text(s)

g = pathlib.Path('android/settings.gradle')
s = g.read_text()
s = re.sub(r'(id "com.android.application" version )"[^"]+"', r'\1"8.7.3"', s)
s = re.sub(r'(id "org.jetbrains.kotlin.android" version )"[^"]+"', r'\1"2.1.0"', s)
g.write_text(s)

g = pathlib.Path('android/gradle/wrapper/gradle-wrapper.properties')
g.write_text(re.sub(r'gradle-[\d.]+-(all|bin)\.zip', 'gradle-8.9-all.zip', g.read_text()))
print('android folder ready')
