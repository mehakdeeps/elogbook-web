# v11.3.0 - iOS support

- iOS build: `.github/workflows/ios.yml`, `tools/ios_setup.py`, `IOS_GUIDE.md`. iPhone + iPad, iOS 15.5+.
- iPad-safe sharing (`shareFilesSafe` in lib/util.dart).
- Store wording follows the platform (App Store / Apple ID on iOS, Google Play / Google account on Android).
- iOS launcher icon enabled (alpha removed).
- Account deletion (Settings > Account > "Delete account and all data") now also deletes the pilot's photo files and the SQLite journal/wal/shm files, and clears the remember-me pointer. Needed for App Store review (guideline 5.1.1(v)).

Files: lib/access.dart, lib/auth.dart, lib/db.dart, lib/settings.dart, lib/util.dart, logxl.dart, unitpilots.dart, pubspec.yaml (11.3.0+35).
