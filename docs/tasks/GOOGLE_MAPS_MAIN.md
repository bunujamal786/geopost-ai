# Task: Google Maps becomes the main map (owner decision, 2026-11-19)

## Why
The owner tested the area and OSM shows too few roads and houses. Google Maps
is now the main map for GEOPOST AI. OSM stays only as the automatic fallback
when there is no Google key or Google rejects the key.

This changes an earlier rule: AGENTS.md says "the pilot preference is zero
budget, no Google Cloud billing". The owner accepts Google billing with a
budget alert. Update AGENTS.md to say so.

## Rules that do not change
- Work on branch `full-structure`. Do not push.
- Before every commit: `flutter test` all PASS and `flutter analyze` shows no
  new issues. A commit that fails is not allowed.
- The key lives only in `mobile/.env` (gitignored), read at build time with
  `--dart-define-from-file=.env`. Never put it in source, URLs, logs or errors.
- Coordinates are never shown in the UI, logs or QR.
- Store only the point and address text the resident confirms. Never store
  Google's coordinates or place details (Places: max 30 days).
- One map provider per screen. Never draw Google content on an OSM map.
- No emulator-only addresses (10.0.2.2, localhost) in phone code paths.

## What to change
1. **One app-wide switch.** Decide the provider ONCE at start-up:
   key present → Google on every map screen; no key → OSM on every map screen.
   If Google rejects the key on any screen, switch the whole app to OSM for
   that session and show one short message. Today only RegPin has this switch
   (router.dart line ~183). Move it to a shared place (e.g. `lib/maps/map_provider.dart`).
2. **RegPin (entrance picker):** keep `GooglePinScreen` as the default. Keep the
   fixed centre pin, my-location button, Places search and Satellite toggle.
3. **Navigate** (`screens/home/navigate_screen.dart`, `_EntranceMap`): Google map
   with the entrance marker and the rounded distance. "Start navigation in
   Maps" behaviour and the consent rule stay exactly as they are.
4. **Delivery house** (`screens/delivery/delivery_house_screens.dart`): Google map
   with the delivery partner dot and the entrance marker. Distance and ETA
   text stay as they are.
5. **House map** (`maps/house_map_screen.dart`, KML overlays): first check whether it is
   still reached from any live route. If it is, give it the same Google/OSM
   switch (polygon, points and routes as Google polygons/markers/polylines).
   If it is not live, leave it and say so in the report.
6. **Esri satellite:** leave the code, but it is no longer needed when Google
   is on. Do not ask for an Esri key.
7. **Admin web:** out of scope.

## Tests to add
For RegPin, Navigate and Delivery house: one test that shows the Google map
when a key is given, one that shows OSM with no key, and one that falls back
to OSM when Google reports the key is rejected. No real network in tests.

## Documents to update in the same round
- `docs/design/FLOW.md`: line 36 ("no paid SDK") and line 42 (search through the
  backend / Nominatim) now say Google Maps + Places from the app, OSM +
  Nominatim only as fallback. Line 49: Welcome has no dots now.
- `AGENTS.md`: the zero-budget note and the map sections.
- `docs/HANDOFF.md`: current state after this round.

## Report back
Commits, test count, what is NOT tested on the S23, and anything that needs
the owner (key, billing, legal).
