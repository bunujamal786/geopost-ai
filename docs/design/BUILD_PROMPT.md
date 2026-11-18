# Task: build the GEOPOST AI citizen app UI in Flutter from the approved design

Read first: CLAUDE.md, AGENTS.md, docs/design/README.md, docs/design/screens/*.dc.html,
docs/design/png/*.png and GEOPOST_AI_Build_Guide_0_to_100.pdf (chapters 4 to 7).
The design PDF export shows the target look. Each `.dc.html` is the exact layout, colours, sizes and copy for one screen.

## Rules (from AGENTS.md, do not break)
- Back up every file you change into `backups/` with a timestamp before editing. Do not delete the working map, KML or GPS code.
- No paid service, no billing, no new API keys. Open-source packages only (state each package you add and why).
- Keep three location values separate (inside reading, entrance GPS reading, resident-confirmed entrance). Never show a hand-placed pin as a GPS fix.
- No coordinates in the QR, in logs or on screen except where the existing map picker already shows them for the owner.
- The backend does not exist yet: use clearly marked demo data in one `demo_data.dart` file and a small repository interface, so the API can replace it later.
- Test results are PASS, FAIL or NOT TESTED. Emulator never counts as real-phone GPS.
- Do not start Stage 5 (backend/database). Do not touch `main_backup.dart`.

## Fixes to apply while building
1. House-match screen must NOT name locked houses. Show "A similar house, not on your list".
2. Placeholder text colour #6B675F (not #8A857B).
3. "Verified" means the record was reviewed by the pilot team, not ownership.

## Build in this order. After EACH step: run `flutter analyze` and `flutter test`, fix, then stop and show me the result before the next step.
1. Theme: colour tokens, Newsreader and Inter (bundle the open-source font files as assets, no network fetch), radii 28/20, 56 px pill buttons, 44 px touch targets, shared widgets (PrimaryPillButton, OutlinePillButton, VerifiedChip, LockNote, ScreenScaffold, WordmarkDot).
2. Navigation: go_router (or Navigator 2 if you justify otherwise), routes for all 32 screens, bottom tabs for Home, My ID, Household, Settings.
3. Start: Welcome, Login, Otp (UI only, fake sign-in, label it demo).
4. Home and House ID card (generated QR from a demo opaque token, using an open-source QR package), Share securely, Navigate (reuse the existing OSM map, light use, credit visible), Photo and landmarks, Notifications.
5. Registration: Address, GPS capture, Entrance pin, Review, Done, GpsDenied. Wire these to the EXISTING location_capture.dart and map picker, keep their tests passing.
6. Household: list, member, add member, activity. Settings.
7. Delivery app screens: DeliveryList, ScanLabel, LabelRead, LabelMatch, NoMatch, DeliveryHouse, Proof, DeliveryFailed, History. Camera and on-device text reading are placeholders for now (document ML Kit has no Malayalam; Tesseract to be tested later).
8. Admin screens as a separate web entry later: skip for now and list as pending.

## Quality
- Widget tests for each new screen (renders, main button works, no overflow at 360x640 and at 1.3x text scale).
- Accessibility labels on every icon button.
- Update AGENTS.md progress table honestly (what is done, what is NOT TESTED).
- Finish each step with: files changed, packages added, analyze/test output, and what I should check on the emulator.
