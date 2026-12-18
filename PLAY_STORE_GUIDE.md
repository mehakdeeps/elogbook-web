# e-logbook v9 - Google Play Store guide

## 0. Your question: can the app be free for 2 days, then paid?
**Not as a "paid app".** On Google Play a paid app is paid at download (users only get a short refund window), and a free app can never be changed into a paid app later. Google's free trials exist only for subscriptions.

**What v9 does instead (the standard way):**
- The app is **free to download**.
- It runs fully for **2 days** (the trial starts when the app is first opened).
- After 2 days a screen asks for a **one-time purchase** (an "in-app product", not a subscription). Until the user buys, the only things they can do are buy, restore a purchase, or save a backup copy of their data.
- Everything stays on the phone. There is no server.

Limits you should know: the trial and purchase check live on the phone, so a determined user could tamper with it, and clearing app data can restart the trial (Android's normal backup usually restores it on reinstall). For a small one-time price this is the normal trade-off.

## 1. Put the project on GitHub
1. Create a repository (private is fine) and upload everything in this folder, including the `.github` folder.
2. Make sure the branch is `main`.

## 2. Create your signing key (once)
1. GitHub > Actions > **Create upload keystore (run once)** > Run workflow.
2. Open the finished run, download the artifact **upload-keystore-PRIVATE**. Unzip it. It holds `upload-keystore.jks` and `SECRETS-keep-private.txt`.
3. Repo > Settings > Secrets and variables > Actions > New repository secret. Add four secrets from that text file:
   - `KEYSTORE_BASE64` (the long line)
   - `KEYSTORE_PASSWORD`
   - `KEY_PASSWORD`
   - `KEY_ALIAS` (value: `upload`)
4. Keep both files somewhere safe (cloud drive + pen drive), then delete the artifact from the run page. Never share them.
   (Google Play App Signing holds the real app key, so a lost upload key can be reset through Play support, but keep it safe anyway.)

## 3. Build
1. Actions > **Build e-logbook for Google Play** > Run workflow (it also runs on every push to main).
2. Download two artifacts: **e-logbook-PlayStore-AAB** (`app-release.aab`, this is what you upload) and **e-logbook-test-APK**.
3. This version has not been compiled by me (I had no Flutter SDK). If the build shows a red error, copy the error text and send it to me; fixes are usually one line.
4. App identity: name **e-logbook**, package ID **com.mehakdeep.elogbook**. The package ID can never change after publishing. The old build used `com.mehakdeep.flightlog`, so the new app installs next to it as a separate app (see step 9).

## 4. Play Console: create the app
1. Create app > name `e-logbook`, default language, **App**, **Free**, accept the declarations.
2. Set up your app: Privacy policy URL (see step 7), Ads = No, App access (all functionality available; mention it has a login created inside the app), Content rating questionnaire, Target audience = 18+, Data safety (step 7), News/Government/Health declarations = No.
3. Complete your merchant (payments) profile with bank and tax details. This is required to sell the in-app product.

## 5. Create the one-time product
Monetize > Products > **In-app products** > Create product.
- Product ID: **`elogbook_unlock`** (exactly this, it is in the code)
- Name: Unlock e-logbook. Description: One-time purchase for full access.
- Price: set your price in INR (Google converts for other countries). Check the minimum allowed price. Google keeps a service fee on each sale (see the current rate in Play Console help).
- Activate it. It becomes usable once an app version with billing is uploaded.

## 6. Testing (required for new personal accounts)
1. Testing > **Closed testing** > create track > upload `app-release.aab` > add a tester list (email addresses).
2. Personal developer accounts must run a closed test with a minimum number of testers for a minimum number of days before applying for production (at the time of writing: 12 testers, 14 days in a row; confirm the current rule in Play Console).
3. Settings > **License testing**: add your own Gmail so you can test the purchase without being charged.
4. Testers install through the opt-in link, and you test the purchase from that Play Store install (billing does not work from the sideloaded APK).
5. Version numbers: each upload needs a higher number. Change `version: 9.0.0+11` in `pubspec.yaml` (the number after `+` must go up every upload).

## 7. Store listing and policy
- **App icon:** `store_listing/app_icon_512.png`. **Feature graphic:** `store_listing/feature_graphic_1024x500.png`.
- **Screenshots:** at least 2 phone screenshots (take them on your phone).
- **Privacy policy:** publish `PRIVACY_POLICY.md` as a public page (a public GitHub Pages page or a public Gist works) and paste the link. Fill the contact line first.
- **Data safety form:** the app collects no data. Its only network use is downloading the public daily "Let's learn" article from Wikipedia (no personal data is sent), so declare Internet access but answer "No data collected / No data shared". Answer "No data collected / No data shared". The camera is used only on the phone to scan a QR code. Purchases are handled by Google Play.
- **Short description (80 chars):** Offline pilot logbook, currency and clearance manager.
- **Full description:** e-logbook is a private, offline logbook for pilots. Log sorties and simulator sessions, track currency and clearances, see hours by aircraft and type of flying, view airports visited on a map, export logbook pages to Excel, and back up or restore your data. Your data stays on your phone. Free for 2 days, then a one-time purchase unlocks it.
- Add your contact email (required) in the listing.

## 8. Go to production
After the closed test period: Production > Create release > pick the tested bundle > roll out. First review can take several days.

## 9. Moving your existing data (the important part)
Your old backup works in v9; the restore merges data and never overwrites.
1. Old app: Settings > **Back up database file**, save the `.db` file somewhere you can reach (Drive, WhatsApp to yourself, or pen drive).
2. Install the new e-logbook, create your pilot account (username + password).
3. Settings > Data and backup > **Restore from database file(s)**, pick the `.db` file(s). You can pick several.
4. Check Home, Logbook and Currency, then remove the old app.

## 10. What changed in v9
- 2-day free trial, then one-time Google Play purchase (screen: unlock, restore purchase, save a backup).
- Settings > Access shows trial or unlocked status.
- Login/splash footer now reads "Developed by Mehakdeep Singh" with "Report bugs: 7340944427" below.
- Launcher icon: the book and aircraft are larger (adaptive-icon inset reduced from 16% to 4%).
- The word "AFO" removed from the app.
- Android App Bundle build with release signing; package ID `com.mehakdeep.elogbook`; camera marked optional so the app is not hidden from phones without one.
- Backup/restore (merge) unchanged and still reads old databases.
