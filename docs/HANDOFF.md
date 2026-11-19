# GEOPOST AI: handoff note (updated 2026-11-19, after commit 8efa28c)

Read this first in a new chat, then docs/design/FLOW.md and AGENTS.md.

## Product
Postal address intelligence. Digital House ID (GP-XXX-XXX-XXX), opaque QR token, resident-confirmed entrance, delivery-partner last-mile. Pilot: Mongam, Manjeri, Malappuram, Kerala. Stack: Flutter app (demo data, no backend yet) + FastAPI (pending) + PostgreSQL/PostGIS (pending).
Main aim: a delivery partner finds the house quickly. The resident only (1) marks the house, (2) gives household details. One consent covers delivery-partner access and directions (withdrawable in Settings > Delivery partner access).

## Rules (do not break)
- Never show or log coordinates. QR holds an opaque token only.
- Store only the point and address text the resident confirms. Never store Google's coordinates or place details.
- One map provider per screen. Never draw Google content on an OSM map.
- No secrets in code. The Google key lives only in `mobile/.env` (git-ignored). Never commit .env or key files. Never put the key in source, URLs, logs or error text.
- No emulator-only addresses (10.0.2.2, localhost) in phone code paths.
- Before every commit: `flutter test` all PASS and `flutter analyze` no new issues.
- Branch `full-structure`. Claude Code must not push unless told. Repo stays Private.
- "Fixed" by Claude Code is not PASS. The owner tests on the real phone (Samsung S23 Ultra).
- Blur real home locations in screenshots shared in chat.

## Maps (owner decision 2026-11-19)
- Google Maps is the main map on every map screen: entrance pin (fixed centre pin, my-location, Places search, Satellite = hybrid), Navigate (entrance marker), Delivery house (partner + entrance markers, distance/ETA).
- Provider is decided once per app session in `mobile/lib/maps/map_provider.dart`. No key, or Google rejects the key -> OSM + Nominatim on every map screen for that session, with one short message.
- **One Google key must have all three APIs enabled: Maps SDK for Android, Places API (New), Geocoding API.** Nothing else is needed.
- Session key check: the first Google map screen runs ONE Geocoding request for the pilot-area centre (public point, never a house; key/URL never logged). It proves only the Geocoding API works, NOT the Maps SDK — if Maps SDK for Android is not enabled, Google screens can still show a blank map.
- Google billing is accepted with a budget alert. The owner creates the account, billing, budget alert and key; Claude Code never does.
- Build with the key: put `GOOGLE_MAPS_API_KEY=...` in `mobile/.env`, then `flutter run --dart-define-from-file=.env`. For an Android-app-restricted key also add `GOOGLE_ANDROID_CERT_SHA1=...`.
- Google terms read (ToS + Service Specific Terms): Places coordinates cacheable max 30 days; Geocoding results only for the app's own end-user feature; no Google content on a non-Google map; no creating content from Google Maps Content. **Legal review needed before the pilot.**
- Esri satellite (key-optional) remains on the OSM picker only; not needed when Google is on.

## State
- Branch `full-structure` (not pushed): all designed screens built with demo data (resident flow, registration GPS -> pin -> details -> review -> ID, household, settings, delivery app with matcher and maps hand-off, admin under /admin). 296 tests pass.
- NOT verified on a real phone: everything. The S23 has been running an old build (before the search fix and Household). S23 was not visible over USB in these sessions (use a data cable, File transfer, allow USB debugging).
- Known gaps: camera / label reading / offline detection / admin login are demo stand-ins; Malayalam only on Welcome (draft, needs native review); resident-delivery consent link needs the backend; Navigate shows no distance (no current position on that screen).
- `house_map_screen.dart` is not reachable from any live route (legacy).
- GPS test sheet: all 15 stay NOT TESTED until rerun on the S23.

## Open decisions
1. Keep two GPS readings, or reduce to one (the final pin is placed by the resident anyway).
2. Legal review: Google terms for a house-entrance registry; consent wording (DPDP).

## Next steps
1. Owner: create the Google key with the three APIs, billing and budget alert; put the key in `mobile/.env`.
2. Install the current `full-structure` build on the S23 and run: Welcome, Login, OTP (any 6 digits), Consent, GPS, entrance pin (search "Olamathil", Satellite), details, review, ID issued, Household; then /delivery, Rose Cottage, Start navigation.
3. Rerun the 15 GPS tests on the S23 and record real numbers and dates.
4. Later (owner says when): merge `full-structure` to main, backend, auth, security, admin web.

## Links
- Design canvas: https://claude.ai/artifact/8b9bXygKRqmxtgp5Wheqgh
- GPS test sheet: https://claude.ai/artifact/5cFWbgdJ8Z9CLz2jhYx2Ph
- Repo: https://github.com/bunujamal786/geopost-ai (Private)
- Task for this round: docs/tasks/GOOGLE_MAPS_MAIN.md
- Untracked leftover: docs/design/_to_delete_LanguageFirst.html (delete manually).
