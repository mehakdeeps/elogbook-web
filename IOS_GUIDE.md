# e-logbook v11.3 - iOS (iPhone + iPad) guide

Same idea as the Android build: push to GitHub, run a workflow, download the result. The workflow runs on a Mac in the cloud, so **you do not need a Mac**.

## What changed for iOS (nothing was removed)
- New workflow `.github/workflows/ios.yml` (manual run) and `tools/ios_setup.py`.
- Camera + photo-library permission texts (QR scanner, photo pickers), app name, iOS 15.5 minimum, export-compliance flag.
- Account deletion now also removes pilot/aircraft photo files and SQLite side files, and the button is labelled "Delete account and all data".
- iPad-safe sharing (`shareFilesSafe` in `lib/util.dart`). Without it, Share / Export crashes on iPad.
- Purchase messages say **App Store / Apple ID** on iPhone, **Google Play / Google account** on Android.
- iOS app icon via `flutter_launcher_icons-ios.yaml` (transparency removed, Apple rejects icons with alpha).
- Version is now 11.4.0+36. The iOS workflow overrides the build number with a rising number on every run.

## 1. Apple Developer account (required)
Join the **Apple Developer Program** (about US$99 per year) at developer.apple.com. Approval can take a day or two. In App Store Connect, under Business, accept the **Paid Apps Agreement** and add bank and tax details (needed to sell the unlock).

## 2. Register the app
1. developer.apple.com > Certificates, IDs & Profiles > **Identifiers** > + > App IDs > App. Bundle ID (Explicit): `com.mehakdeep.elogbook`. Tick **In-App Purchase** (usually on by default).
2. App Store Connect > Apps > **+ New App**: iOS, name `e-logbook`, same bundle ID, any SKU.
3. App > Monetization > **In-App Purchases** > create a **Non-Consumable** with Product ID exactly **`elogbook_unlock`**, set the price, add a display name, description and a review screenshot of the unlock screen.

## 3. Signing files and GitHub secrets (no Mac needed)
On any computer with OpenSSL:

```
openssl genrsa -out ios.key 2048
openssl req -new -key ios.key -out ios.csr -subj "/emailAddress=YOU@EMAIL/CN=Your Name/C=IN"
```
1. Certificates > + > **Apple Distribution** > upload `ios.csr` > download `distribution.cer`.
2. Make the .p12:
```
openssl x509 -in distribution.cer -inform DER -out distribution.pem -outform PEM
openssl pkcs12 -export -inkey ios.key -in distribution.pem -out distribution.p12
```
(choose a password; remember it)
3. Profiles > + > **App Store Connect** (distribution) > pick the App ID and the certificate > name it e.g. `elogbook AppStore` > download the `.mobileprovision`.
4. Users and Access > Integrations > **App Store Connect API** > generate a key with role *App Manager*. Download the `.p8` (one time only). Note the Key ID and Issuer ID.
5. Base64 the files (`base64 -i file | tr -d '\n'`, or on Linux `base64 -w0 file`) and add these GitHub secrets (Repo > Settings > Secrets and variables > Actions):

| Secret | Value |
|---|---|
| `IOS_CERT_P12_BASE64` | base64 of `distribution.p12` |
| `IOS_CERT_PASSWORD` | the .p12 password |
| `IOS_PROFILE_BASE64` | base64 of the `.mobileprovision` |
| `APPLE_TEAM_ID` | 10-character Team ID (developer.apple.com > Membership) |
| `ASC_KEY_ID` | API key ID |
| `ASC_ISSUER_ID` | API issuer ID |
| `ASC_KEY_P8_BASE64` | base64 of the `.p8` |
| `CARTO_API_KEY` | already used by the Android build |

Keep `ios.key`, the .p12 and the .p8 somewhere safe and never upload them to the repo.

## 4. Build
GitHub > Actions > **Build e-logbook for iOS (IPA + TestFlight)** > Run workflow. It builds the IPA, attaches it as `e-logbook-iOS-IPA` and (if the API key secrets exist) uploads it to TestFlight. The build then shows up in App Store Connect > TestFlight after a few minutes of processing.

This has **not been compiled** (no Flutter or Xcode was available while preparing it). If a step shows red, send me the error text; fixes are usually one line.

## 5. Test the purchase
- App Store Connect > Users and Access > **Sandbox** > add a sandbox tester (a fresh email).
- On the iPhone: install via TestFlight, buy inside the app and sign in with the sandbox account when asked. No real money is charged.
- The first time, the price can take a while to appear after creating the product. The Billing diagnostics area in the unlock screen shows what the store returned.

## 6. App Review checklist (the usual rejection reasons)
- **Account deletion:** done. Settings > Account > **Delete account and all data** (asks for confirmation and the password). It removes the login, logbook database, photos and settings from the device. In the review notes, say where it is: "Settings > Account > Delete account and all data". Accounts are stored only on the device, there is no server.
- **Restore Purchases** button: already in the app.
- **Review notes:** say that the app has a built-in pilot login created on first start, works fully offline, and the unlock is a one-time non-consumable purchase. Provide a demo login if the reviewer needs one.
- **Privacy:** publish `PRIVACY_POLICY.md` as a public page and paste the URL. Privacy "nutrition label": Data Not Collected. (The only network use is the public Wikipedia article and map tiles.)
- **Screenshots:** the 6.9-inch iPhone size is required; the 13-inch iPad size is required because the app also runs on iPad.
- **Age rating / category:** Category Navigation or Productivity (or Reference); 4+.
- Export compliance question is pre-answered by `ITSAppUsesNonExemptEncryption = false`.

## 7. Not carried over from Android
- Android backup restores the free trial after reinstall; on iOS, deleting the app clears the trial and the "unlocked" flag, but the **purchase is restored** by tapping Restore Purchases (same Apple ID).
- Backup and Excel export go through the iOS share sheet; "Save to Files" works from there.
