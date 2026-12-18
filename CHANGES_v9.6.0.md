# e-logbook v9.6.0 (from 9.5.0) - NOT compiled or tested

Back up your current app and database first. New table: extra_open (created automatically, no version bump needed).

## Limits of 9.5.0 now covered
- Rename / delete a column, edit its previous hours and currency: Settings > Extra hours columns (also "Manage columns" in the sortie form).
- Previous hours can be entered per aircraft (flying and simulator) as well as "not tied to an aircraft".
  Single-aircraft exports and the active-aircraft rows now include that aircraft's previous hours.
- Extra hours now show on screen: per sortie and as a total line in both logbook lists, in Statistics, and as CAT IR requirement types ("Custom: NVG").
- Changing a column's currency validity updates its currency; adding a currency later back-fills renewals from past sorties.
- Fixed: one bad HH:MM field no longer hides other fields' errors.
- A column's own currency no longer appears in the manual clearance tick-list (it renews from hours only).

## Logbook page (Excel)
Custom columns sit to the right of "Instr/Cloud Flying - Actual", numbered (14), (15)...
They follow the same rows as the standard columns: brought forward, sorties, active aircraft (month and progressive),
Page Total and Aggregate Total. They are NOT in columns (1)-(13) or in the grand totals.
The old "Extra hours" second sheet was removed (the same data is now on every page).

## Statistics
Achievement levels (Bronze to Legend) per kind of flying: total, sorties, day, night, dual, first pilot, second pilot,
route captain, single/multi engine, actual/simulated instrument, ILS/IAP approaches, simulator, custom hours.
Distance: nautical miles flown (great circle between take-off and landing airfield), legs, longest legs, by year,
by aircraft, airfields and countries visited, times around the Earth.

## 9.6.1 - in-app preview
Preview icon (eye) next to the Excel export in the flight logbook, simulator logbook and aircraft history; preview buttons on the two export tiles in Settings;
"Generate monthly summary" now asks Preview or Download/share after you pick the month.
The preview shows the same logbook pages (brought forward, sorties, active aircraft rows, page and aggregate totals, grand totals, custom hour columns),
a page picker, pinch-to-zoom, nothing is saved. A share button inside the preview downloads the Excel file when wanted.

## 9.6.2 - backup includes photos
Backup now creates one .elbk file holding the database, the pilot photo and every aircraft photo (backup.dart: createBackupFile).
Restore accepts .elbk and older .db files. Photos are restored only for a pilot/aircraft that has no photo on the phone, so nothing is overwritten.
Both backup buttons (Settings and the purchase screen) use the new file. Old .db backups contain no photos.

## 9.7.0 - game-style UI
- Brighter palette (pink, orange, lime, teal, indigo) and bold type; cards are tinted with their own colour.
- Home: pilot card with Level and progress bar (Rookie, Cadet, Aviator, Skilled, Veteran, Ace, Legend by flying hours),
  one "Heads up" card for drafts, medical and currency alerts, four colourful hour tiles (flying, simulator, day, night),
  currencies and clearances as coloured status pills, and an Explore grid (achievements, aircraft, fatigue, airports, CAT IR, extra hours).
- Settings: Pilot and Unit sections are now tile grids.
- Statistics: tile summary at the top, each achievement group in its own colour.
- Bottom bar: each tab has its own colour.

## 9.8.0 - Let's learn (daily lesson)
- New lib/learn.dart. Once a day, when the app opens, a pop-up shows one lesson: DGCA-syllabus topics, aviation history,
  future of aviation, great aviators or a fun fact (six-day rotation, about 160 topics). Text and picture come from Wikipedia.
- Tomorrow's lesson (text and picture) is downloaded every time the app is opened, so it is already on the phone a day in advance.
  Lessons older than 14 days are removed.
- "Got it!" builds a learning streak. Home > Explore > Let's learn shows today's lesson, tomorrow's download status and earlier lessons.
- Settings > Notifications: switch the pop-up off.
- Needs internet only for downloading; tools/android_setup.py now adds the INTERNET permission. Privacy policy and Play guide text updated.
- If an article name is missing or too short, the next topic is used automatically.

## 9.8.1
- "Read more" button on every lesson opens the full Wikipedia article in the browser (new package url_launcher; android_setup.py adds the https query).
- Let's learn screen has a "Previous 5 days" list; missing days are downloaded on demand. Reach it from Home > Explore > Let's learn or Settings > Pilot > Let's learn.

## 9.9.0 - Weather (IMD satellite and Doppler radar)
New lib/weather.dart. Home > Explore > Weather (also Settings > Pilot > Weather).
- Satellite, Asia sector and Global: Infrared-1, Visible, Water vapour, Cloud-top brightness temp, IR-2, SWIR, MIR.
  Pictures come live from mausam.imd.gov.in/Satellite (INSAT-3DS). Verified IMD addresses: Asia IR-1 and Visible, Water vapour, Global IR-1.
  The other bands use IMD's same naming pattern; Cloud-top brightness temp tries several file names. A band IMD does not publish shows "not available".
- Doppler radar: station list is read from IMD's radar page (built-in list as fallback); each station's image code (for example Mumbai = vrv) is read from IMD's own page.
  Seven products per station: MAX(Z), PPI(Z), PPI close range, PPI(V), rainfall intensity, rain accumulation, volume velocity.
- Zoom: pinch up to 12x, double-tap to zoom in and out. Each image shows the IMD file time (IST) and when it was checked.
- Updating: downloaded fresh on open, refresh button, and every 10 minutes while open.
- Opens in browser: IMD satellite animations, satellite bulletins, rapid scan, RAPID, 3-hour radar animation, INCOIS polar satellites.
- Privacy policy updated (Internet use for weather pictures).
