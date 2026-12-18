# v11.4.0 - web app (installable on iPhone / iPad)

- New platform layer `lib/platform/` (files, network). Phone apps behave as before; the web build stores photos and data in the browser (IndexedDB).
- Network code (weather, METAR, learn) moved from dart:io HttpClient to the `http` package.
- Backup/restore, photo saving, exports (Excel / PDF / CSV), status file import use the platform layer.
- Web paywall: Pay button + device-bound unlock code (`tools/make_unlock_code.py`), 2-day trial kept.
- `.github/workflows/web.yml` builds and publishes to GitHub Pages. `tools/web_setup.py` makes it installable (Home Screen, dark splash, QR library).
- Icon configs split: `pubspec.yaml` stays Android-only; `flutter_launcher_icons-ios.yaml` / `-web.yaml` are used by the iOS / web workflows (fixes an iOS-icon setting that would have broken the Android build).
- Added dependencies: http, web.
