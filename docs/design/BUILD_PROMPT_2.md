# Task: make the GEOPOST AI app complete (Steps 5 to 8) and fix the map

Read first: CLAUDE.md, AGENTS.md, docs/design/README.md, docs/design/BUILD_PROMPT.md (rules still apply),
docs/design/screens/*.dc.html, GEOPOST_AI_Build_Guide_0_to_100.pdf.
Steps 1 to 4 are done and merged (theme, navigation, Start, Home/ID/Share/Navigate/Photo/Notifications).
Real-phone test on Samsung S23 Ultra (Android 16): 6 PASS, 9 FAIL. Results are in the owner's GPS test sheet.

## Owner's decisions
- The "my area" KML pilot boundary is NOT required. The app must work fully without it. Do not delete the KML code or asset (keep in Git, reversible); stop loading it in any required flow, never block or error when it is absent, and remove it from the map screens' default view. Say what you changed.
- The map must actually show on a real phone.
- Build the complete app structure now, with demo data, so every one of the 32 screens exists and is reachable. No backend yet (Stage 5 of the roadmap stays pending).

## Rules (unchanged)
- Back up each file you edit into backups/<date>-<step>-before-edit/ first.
- Work on branch `full-structure`. Commit after each part below. Do NOT push. Do not touch main_backup.dart.
- No paid service, no billing, no new API key. Open-source packages only; list each one added and why.
- Three location values stay separate: inside reading, entrance GPS reading, resident-confirmed entrance. A hand-placed pin is never shown as a GPS fix.
- No coordinates in the QR, in logs, or as visible text on delivery/share screens.
- 48 px minimum tap targets, accessibility labels on icon buttons, honest results: PASS, FAIL or NOT TESTED.
- Fix these design notes: locked houses are never named on the match screen ("A similar house, not on your list"); placeholder text colour #6B675F; "Verified" means reviewed by the pilot team, not ownership.

## Part A: diagnose and fix the map and GPS (do this first)
1. Find evidence for why the map does not show on the real phone (check: tile layer userAgentPackageName set to the app id, INTERNET permission in the main AndroidManifest, tile errors surfaced instead of swallowed, KML load blocking the view, camera/zoom start location). Print the evidence before changing code.
2. Fix it. Show a visible, friendly message when tiles fail to load (offline, blocked) and keep the pin usable. Keep OSM use light (zoom limits, no prefetch, credit visible).
3. GPS capture: from the test sheet, accuracy was Poor and unstable, and "Poor band retry", "accuracy and time shown", "resident-confirmed label", "coordinate copy" and "return to registration" tests failed. Find the cause of each in the code, and fix. Likely first: do not take the first fix; listen to the position stream for up to about 15 seconds, keep the best reading (lowest accuracy radius), stop early when accuracy is 10 m or better, and label the result with accuracy in metres, band and capture time. Offer Retry when over 20 m. Keep the existing TimeoutException handling.
4. Add or update tests. Run `flutter analyze` and `flutter test`. Commit "Part A: map and GPS fixes".

## Part B: Step 5, Registration (Address, GPS capture, Entrance pin, Review, Done, GpsDenied)
Build from docs/design/screens, using the existing location_capture.dart and map picker. Review screen shows the three values separately with correct labels. Store in memory/demo repository only. Commit "Part B: registration".

## Part C: Step 6, Household and Settings
Household list, Member, AddMember (name, relation, masked phone, access level), Activity, Settings (account, privacy, alerts, log out, delete account as a labelled demo). Commit "Part C: household and settings".

## Part D: Step 7, Delivery app
DeliveryList, ScanLabel, LabelRead, LabelMatch, NoMatch, DeliveryHouse, Proof, DeliveryFailed, History. Camera and text recognition stay labelled placeholders (no package yet; note ML Kit has no Malayalam and Tesseract is to be tested). The matcher is a small pure Dart function over demo houses (text only, scores per the guide, locked alternatives, never opens an unassigned house), with unit tests. Commit "Part D: delivery".

## Part E: Step 8, Admin
Admin verification queue and AdminAudit as simple responsive screens in the same app under a clearly marked admin route (a separate web build comes later). Commit "Part E: admin".

## Finish
- Update AGENTS.md progress table honestly (done vs NOT TESTED; backend/database/auth still pending).
- Final report: files changed, packages added, analyze/test output, what I should check on the phone, and the list of any test from the owner's sheet that you believe is now fixed (these stay NOT TESTED until I rerun them on the phone).
- If analyze or test fails and you cannot fix it, stop and report instead of continuing.
