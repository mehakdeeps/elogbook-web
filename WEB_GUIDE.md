# e-logbook web app for iPhone / iPad (no App Store, no $99)

The same Flutter app, built for the browser. Pilots open the link in **Safari**, tap **Share > Add to Home Screen**, and it runs like an app (full screen, works offline after the first load). Needs iOS 16.4 or newer for the best result.

Your Android and iOS builds are not affected: the web build adds its extra database package only while building.

## 1. Hosting (free): GitHub Pages
1. In the repo: Settings > Pages > Source: **GitHub Actions**.
2. Pages on a *private* repo needs a paid GitHub plan. Use a public repo, or download the `e-logbook-web` artifact from the workflow run and upload that folder to Cloudflare Pages / Netlify (run the workflow with base path `/`).

## 2. Secrets and variables (Settings > Secrets and variables > Actions)
Secrets:
| Name | Value |
|---|---|
| `UNLOCK_SECRET` | any long random text you invent. Keep it private. |
| `CARTO_API_KEY` | same as your Android build |

Variables (the "Variables" tab):
| Name | Example |
|---|---|
| `PAY_URL` | your Razorpay / Stripe payment link (opened by the Pay button) |
| `PRICE_TEXT` | `Rs 499, one time` |
| `CONTACT_TEXT` | `Send your Device ID on WhatsApp +91 ... or to you@mail.com` |

## 3. Build
Actions > **Build e-logbook web app** > Run workflow. When it finishes, the `deploy` step shows the site address (`https://<you>.github.io/<repo>/`). Open it in Safari on the iPhone and add it to the Home Screen.

## 4. How a pilot unlocks
1. The 2-day trial starts on first use.
2. The pilot taps **Pay to unlock** and pays.
3. They send you the **Device ID** shown on the unlock screen (12 characters, e.g. `A1B2-C3D4-E5F6`).
4. You make the code on any computer with Python:
   `python3 tools/make_unlock_code.py A1B2-C3D4-E5F6 YOUR_UNLOCK_SECRET`
5. You send back the code (`XXXXX-XXXXX`); the pilot types it in. It works only on that device.

Tip: in Razorpay/Stripe, add a custom field "Device ID" to the payment link so the ID arrives with the payment.

## 5. Things pilots must know
- **Safari and the Home Screen app keep separate data on iPhone.** Install to the Home Screen first, then create the account there.
- Data is stored in the browser on that phone. Installed Home Screen apps are protected from Safari's automatic clean-up, but deleting the app or clearing website data deletes the logbook. **Tell pilots to make backups** (Settings > Backup). Backup files are normal `.elbk` files and also restore into the Android/iOS apps.
- Clearing website data also resets the trial and the Device ID (they would need a new code).

## 6. Differences from the phone apps
- No App Store / Google Play purchase: unlock codes instead.
- IMD weather images and METAR/TAF come from other websites. Browsers block some of them (cross-site rules), so those screens may show "unavailable". A small proxy can fix this later.
- "Scan from a picture" in Unit pilots is disabled; the live camera scanner and the status-file import work.
- The unlock secret ends up inside the built site, so a determined person could work out codes. Fine for a small paid app; a server-checked licence would be needed for real protection.

## 7. Not compiled yet
No Flutter SDK was available while this was prepared, so the web port is **untested**. Most likely trouble spots, in order:
1. **Backup / restore** on web uses the database library's byte-read/write functions. If a backup fails, send me the message.
2. Build errors from a package that does not support the web (send me the red lines from the workflow log).
3. The first-load size is large (a few MB); the first open on mobile data takes a while.
Please test on a real iPhone: create account > add a sortie > add photo > export Excel > backup > restore.
