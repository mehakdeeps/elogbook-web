"""Patches the iOS project created by `flutter create --platforms=ios` for an App Store / TestFlight build:
app name, camera + photo permission texts (QR scanner, photo pickers), export compliance, iOS 15.5 target
(needed by the QR scanner) and, when signing secrets are given, manual code signing.

Usage:  python3 tools/ios_setup.py            (permissions, name, Podfile)
        python3 tools/ios_setup.py --sign     (also manual signing; needs env vars below)

Env vars for --sign: APPLE_TEAM_ID, PROFILE_NAME (the provisioning profile name)
"""
import os, plistlib, re, sys, pathlib

MIN_IOS = '15.5'
BUNDLE_ID = 'com.mehakdeep.elogbook'

# ---------------------------------------------------------------- Info.plist
plist_path = pathlib.Path('ios/Runner/Info.plist')
if not plist_path.exists():
    sys.exit('ios/Runner/Info.plist not found - run `flutter create --platforms=ios` first')

with plist_path.open('rb') as f:
    info = plistlib.load(f)

info['CFBundleDisplayName'] = 'e-logbook'
info['CFBundleName'] = 'e-logbook'
info['NSCameraUsageDescription'] = 'The camera is used only to scan another pilot\u2019s QR code (Unit pilots).'
info['NSPhotoLibraryUsageDescription'] = 'Choose a photo for your pilot profile or aircraft, or a saved QR code image.'
# The app only uses standard hashing (no custom/non-exempt encryption), so no export paperwork prompt on every upload.
info['ITSAppUsesNonExemptEncryption'] = False
# Lets the backup/export files be reached from the Files app.
info['UIFileSharingEnabled'] = True
info['LSSupportsOpeningDocumentsInPlace'] = True
# Opening https links (Read more, weather) needs nothing extra on iOS.

with plist_path.open('wb') as f:
    plistlib.dump(info, f)
print('Info.plist patched')

# ---------------------------------------------------------------- Podfile (deployment target)
pod = pathlib.Path('ios/Podfile')
if pod.exists():
    p = pod.read_text()
    if re.search(r'^\s*#?\s*platform :ios,.*$', p, re.M):
        p = re.sub(r'^\s*#?\s*platform :ios,.*$', f"platform :ios, '{MIN_IOS}'", p, count=1, flags=re.M)
    else:
        p = f"platform :ios, '{MIN_IOS}'\n" + p
    pod.write_text(p)
    print('Podfile platform set to', MIN_IOS)
else:
    # Standard Flutter Podfile (Flutter keeps an existing Podfile instead of generating its own).
    pod.write_text(f"""platform :ios, '{MIN_IOS}'

ENV['COCOAPODS_DISABLE_STATS'] = 'true'

project 'Runner', {{
  'Debug' => :debug,
  'Profile' => :release,
  'Release' => :release,
}}

def flutter_root
  generated_xcode_build_settings_path = File.expand_path(File.join('..', 'Flutter', 'Generated.xcconfig'), __FILE__)
  unless File.exist?(generated_xcode_build_settings_path)
    raise "#{{generated_xcode_build_settings_path}} must exist. Run flutter pub get first"
  end
  File.foreach(generated_xcode_build_settings_path) do |line|
    matches = line.match(/FLUTTER_ROOT\\=(.*)/)
    return matches[1].strip if matches
  end
  raise "FLUTTER_ROOT not found in #{{generated_xcode_build_settings_path}}"
end

require File.expand_path(File.join('packages', 'flutter_tools', 'bin', 'podhelper'), flutter_root)

flutter_ios_podfile_setup

target 'Runner' do
  use_frameworks!
  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
  target 'RunnerTests' do
    inherit! :search_paths
  end
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
  end
end
""")
    print('Podfile created with platform', MIN_IOS)

# ---------------------------------------------------------------- Xcode project
proj = pathlib.Path('ios/Runner.xcodeproj/project.pbxproj')
x = proj.read_text()
x = re.sub(r'IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;', f'IPHONEOS_DEPLOYMENT_TARGET = {MIN_IOS};', x)

if '--sign' in sys.argv:
    team = os.environ.get('APPLE_TEAM_ID')
    prof = os.environ.get('PROFILE_NAME')
    if not team or not prof:
        sys.exit('--sign needs APPLE_TEAM_ID and PROFILE_NAME')
    needle = f'PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};'
    if x.count(needle) == 0:
        sys.exit(f'Bundle id line not found in project.pbxproj ({needle})')
    signing = (needle +
               '\n\t\t\t\tCODE_SIGN_STYLE = Manual;'
               f'\n\t\t\t\tDEVELOPMENT_TEAM = {team};'
               '\n\t\t\t\t"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "Apple Distribution";'
               f'\n\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "{prof}";')
    if 'CODE_SIGN_STYLE = Manual' not in x:
        x = x.replace(needle, signing)
    print('Manual signing configured for team', team)

proj.write_text(x)
print('Xcode project patched')
