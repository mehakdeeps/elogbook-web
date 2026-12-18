# v11.0.0 - Candy-style simple look

- Bright candy theme: sky-blue gradient, chunky rounded cards and tiles with a thick bottom edge, big bold text. Light is now the default (Dark still available in Settings).
- Removed the rotating hologram/aircraft background and its setting.
- New bottom bar: five big coloured buttons (Home, Logbook, Calc, Sim, Currency).
- Home: pilot level card, one big NEW SORTIE button, two hour tiles (Flying, Simulator), one Currency tile (all good / N due), six big icons (Weather, Learn, Awards, Fatigue, Airports, More).
- One "N things need you" bar replaces the long Heads-up list; tap it to see the items.
- "More" screen holds Pilot profile, Aircraft, CAT IR, Extra hours and Settings.
- Tiles show only an icon, a title and at most one big number.
- Every other screen picks up the new look automatically. Their fields are unchanged; simplifying them one by one is the next step.

Files: lib/theme.dart, lib/home.dart, lib/shell.dart, lib/main.dart, lib/settings.dart, lib/weather.dart, pubspec.yaml (11.0.0+32).

## v11.1.0 - everything simpler, hologram back
- Hologram background is back (softened). Settings > Look and alerts > "Hologram background" turns it off completely.
- Settings is now six big buttons (My tools, Account, Look and alerts, Data and backup, Unlock, Help); each opens only its own short page.
- Sortie form: date, aircraft, pilots, exercise and flight-time counters stay in front. Duty times and fatigue, Extra hours, Route and instrument hours, and Clearance update fold away until tapped.
- Pilot profile: Medical dates, Flying summary and Rank history fold away until tapped.
- New reusable "Fold" card in lib/theme.dart for the same treatment on other screens. No feature was removed.

## v11.2.0 - simplification finished
Folded away until tapped (nothing removed): Aircraft form (simulator logbook), Aircraft detail (hours by type), CAT IR rule form (other hours that also count), Currency detail (renewal history, credit log), Fatigue (limits, recent duties), Statistics (every card), Extra hours (previous hours, whole logbook and by aircraft).
