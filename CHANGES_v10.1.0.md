# v10.1.0 - METAR, TAF and runways

## Weather > Airport weather
- **METAR and TAF screen**: type one or many ICAO codes (space, comma or new line, e.g. `VIDP VIAG VABB`; a 3-letter code is read as IATA if it is in the bundled list) and tap GET WEATHER.
  - Choose what to show: METAR, TAF, Runways. METAR history: latest, 3, 6, 12 or 24 hours.
  - Summary list for several airfields (flight category colour, wind, visibility, temperature/dew point, QNH, report time), then one full card per airfield.
  - Decoded METAR: observation time (UTC and IST, age, stale warning), wind, visibility, weather, clouds, ceiling, temperature, dew point, spread, humidity, fog warning, QNH (hPa and inHg), pressure altitude, density altitude, trend, raw text with copy button.
  - Decoded TAF: issue and validity time, every period (base, FROM, BECOMING, TEMPORARY, PROB) with wind, visibility, weather, clouds, wind shear, icing, turbulence and its own flight category.
  - Runways: every runway with length, width, surface, headings, headwind/tailwind and crosswind (left/right, with gusts) from the latest METAR, best runway, elevation, magnetic variation, frequencies.
  - "My airfields" fills the box from your logbook; recent codes are kept as chips.
  - If an airfield has no METAR the app asks what you want: nearest airport that has a METAR (with distance and bearing) or current model weather at that position.
- **Weather map**: interactive map of live METAR stations (colour = VFR / MVFR / IFR / LIFR, arrow = wind direction). Pan and zoom, tap any station for METAR, TAF and runways. Search box jumps to any ICAO code.
- Also reachable from the Airports list (cloud button on each airfield), from the Airports route map (select an airfield, then METAR / TAF) and from the cloud button in the route map's top bar.

## Notes
- Data: NOAA Aviation Weather Center (aviationweather.gov). Needs internet. Privacy policy updated.
- Files: lib/metar.dart (new), lib/weather.dart, lib/airports_screen.dart (map tile constants made public), lib/home.dart, lib/settings.dart, PRIVACY_POLICY.md, pubspec.yaml (10.1.0+31). No new packages, no database change.
