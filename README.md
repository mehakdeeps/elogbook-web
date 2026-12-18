# e-logbook (v9)

v9 is the Google Play release: 2-day free trial then a one-time purchase, App Bundle build with signing, larger icon, new login footer. See PLAY_STORE_GUIDE.md for every step.

## (v8 notes)

Offline pilot logbook, currency and clearance manager. Flutter, Android. Developed by Mehakdeep Singh.

## What is new in v8
- Every logbook / simulator / per-aircraft summary is an Excel file in the Flying_Log_Book page format: one page per month, brought-forward row first, monthly and progressive hours of the active aircraft, then Page Total and Aggregate Total.
- Settings and the logbook screens have "Generate monthly summary".
- Exercise column: EX(T/O-LDG)APP RWY,NOTE.
- Active aircraft, new CAT IR rule engine (any hour type, individual aircraft, required/optional, any-N-of sets, simulator/co-pilot credits), "Not eligible" clearance (hides the currency), edit only via the three-dots menu, redesigned Airports Visited, 2D background aircraft, new icon.

## Earlier: v3-v4 (v4 adds either/or sets in CAT IR and a camera error message on the scanner)
- Pilot accounts (username + password) on one phone; log out / switch; each pilot has a separate database file.
- Initial setup: profile, aircraft + tail numbers, previous flying hours, previous simulator hours, current currency status, clearances.
- Currency tab has two parts: CURRENCY and CLEARANCE (captain / copilot / eligible; expires with the currency).
- CAT IR (W, CW, CG, BG, BMG, AMG, C, B, A) in the profile; Settings > CAT IR requirements defines the hours per category
  (including "any one of" groups); the Clearance page shows what is left.
- Aircraft: several tail numbers per aircraft, simulator type and which logbook entries the simulator logbook shows.
- Logbook: tail-number list + search, previous pilot names list + search, route / instrument validation pop-ups,
  unfinished sorties auto-saved as drafts, searchable clearance update.
- Home: Total flying hours > aircraft > every type of hours (dual / first / second / solo day and night, emulated and actual instrument, route captain).
- H:M calculator (normal-calculator style).
- Backup + restore: restore one or many database files; data is merged, never overwritten.
- Unit pilots: Settings > Share my status shows a QR (several codes if large); Scan pilot adds it to Unit pilots; view by pilot or by clearance.
- Profile: annual medical, AEB exam (valid 1 year, reminders), AEB, OPTRAM, CRM dates.
- Rounded neon UI with a slowly rotating 3-D wire-frame aircraft (can be switched off in Settings).

## Build
Push to GitHub (branch main) -> Actions -> "Build e-logbook for Google Play" -> download the AAB (for Play) and the test APK. First run "Create upload keystore" once (see PLAY_STORE_GUIDE.md).

## Notes
- Old FLIGHTLOG v2 data: use Restore from database file with the old `flightlog_v2.db` if you have a copy.
- There is no password recovery - keep backup files.
