# v10.0.0 - Fatigue meter fed from the sortie form

## Sortie form
New panel "Duty and flight times" (actual sorties only):
- Duty start, Takeoff, Landing, Duty end, entered as 24 h clock times. Dates are worked out automatically
  (takeoff is on the sortie date; duty start is the latest matching time before takeoff; landing and duty end follow it).
- Empty duty start / duty end are estimated from takeoff and landing.
- "Same duty as the previous sortie" copies the duty start and settings for multi-leg duties.
- "More duty details": international sortie, mission type, extra crew, in-flight rest, approvals,
  post-flight time, time zones, and how a short gap before this duty was handled (normal / split duty / reduced rest).
- Live "Fatigue check" under the panel: duty against its limit, rest needed, earliest next reporting,
  30-day and 12-month flying, and any problems found.
- International / time zone are suggested from the takeoff and landing airfields (check them).

## Fatigue meter (rebuilt)
- Dial 0-100+ % showing the limit you are closest to, with the name of that limit.
- Status: on duty (time used / left) or resting (rest taken / needed, earliest next reporting).
- Limits: duty in 72 h, flying in 30 days, flying in 12 months, nights flown past midnight.
- Recent duties list; tap one for the full breakdown of its limit and rest.
- "Other duty" button for ground duty, standby or flights not logged in the app.
- Settings: one-way travel time.
- The old "type your own limits" screen is gone; the rules are built in.

## Rules built in
Duty limit (12 h or 16 h by mission and aircraft, extra-crew extension, split-duty credit, approvals), rest after duty
(12 h + 50 % of duty beyond the limit + 50 % of time in the night low + post-flight and travel allowances, one local
night after very long international duties, 24 h after a third night past midnight, 10 h reduced rest),
duty in 72 h, a second extended duty within 72 h, 30-day and 12-month flying, and a minimum-crew reminder for long range flights (one leg of 10 h or more).

## Data
Database version 3 (15 new columns on sorties, added automatically). Older backups import normally;
sorties without times still count towards the flying limits.

## Files changed
lib/fatigue_engine.dart (new), lib/fatigue.dart (rewritten), lib/sortie_form.dart, lib/db.dart,
lib/sortie_list.dart, lib/util.dart, lib/home.dart, pubspec.yaml (10.0.0+25).

## Weather
- Removed Infrared-2, Shortwave IR and Mid-wave IR from the Asia sector list (IMD does not publish them on its public page).
- Cloud-top brightness temperature is kept; it hides itself if IMD is not publishing it.
- Removed "Satellite animations" and "RAPID" (their IMD pages ask for a username and password) and the animation button in the satellite screen.

## Airports visited
- The map is now a real map with country borders, cities and place names (light and dark styles), pan and zoom, great-circle route arcs that get thicker the more often a route is flown, and airfield dots sized by use. Needs internet for the map pictures; without it the airfields and routes still show on a plain background.
- New packages: flutter_map, latlong2. Privacy policy updated.
