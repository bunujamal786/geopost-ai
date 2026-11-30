# GEOPOST AI: handoff note (updated 2026-11-29, r9 tested on the S23, backend B3 built)

Read this first in a new chat, then docs/design/FLOW.md and AGENTS.md.

## Product
Postal address intelligence. Digital House ID (GP-XXX-XXX-XXX), opaque QR token, resident-confirmed entrance, delivery-partner last-mile. Pilot: Mongam, Manjeri, Malappuram, Kerala. Stack: Flutter app (demo data, not connected to the backend yet) + FastAPI + PostgreSQL/PostGIS (local on the Mac in Docker, see `backend/README.md`; B1 foundation, B2 login, B3 resident house data and photos).
Main aim: a delivery partner finds the house quickly. The resident only (1) marks the house, (2) gives household details. One consent covers delivery-partner access and directions (withdrawable in Settings > Delivery partner access).

## Rules (do not break)
- Never show or log coordinates. QR holds an opaque token only.
- Store only the point and address text the resident confirms. Never store Google's coordinates or place details.
- One map provider per screen. Never draw Google content on an OSM map.
- No secrets in code. The Google key lives only in `mobile/.env` (git-ignored). Never commit .env or key files. Never put the key in source, URLs, logs or error text.
- No emulator-only addresses (10.0.2.2, localhost) in phone code paths.
- Before every commit: `mobile/tool/check.sh` PASS (flutter test + analyze, no new issues) and `backend/tool/check.sh` PASS (ruff + pytest).
- Backend: never open, print or copy `backend/.env`; no coordinates or full phone numbers in API responses or logs (last 4 digits only); only owner-approved Python packages; tests on `geopost_test` only.
- Add files to Git by name (never `git add -A` or `git add .`).
- Branch `full-structure`. Claude Code must not push unless told. Repo stays Private.
- "Fixed" by Claude Code is not PASS. The owner tests on the real phone (Samsung S23 Ultra).
- Blur real home locations in screenshots shared in chat.

## Maps (owner decision 2026-11-19, updated)
- **OSM + Nominatim is the main map** on every map screen: entrance pin (r3 drag pin: a marker on the map that moves only by hold-and-drag, My location or a search result, never by zoom or pan; the switched-off Google picker is still a fixed centre pin; my-location, Nominatim search on submit, "Road name not on the map here" chip, optional Esri satellite), Navigate (entrance pin), Delivery house (partner + entrance, distance/ETA).
- **Google Maps is built but switched off** (no key, no billing: the Google Cloud free trial needs a prepayment and all billing accounts are closed). It turns on only if a key is added to `mobile/.env` later. The code (`mobile/lib/maps/map_provider.dart`, Google picker, Places, Geocoding) is kept exactly as built.
- If Google is ever turned on: one key with Maps SDK for Android, Places API (New) and Geocoding API; budget alert; key only in `mobile/.env`; build with `flutter run --dart-define-from-file=.env`; legal review of Google's terms first (30-day coordinate caching, no Google content on non-Google maps, no creating content from Google maps).
- Esri satellite stays key-optional (`ESRI_API_KEY` in `mobile/.env`), shown only on the OSM picker.

## Owner to do
1. **Delete the old Google API key** in Google Cloud > Credentials (it was exposed in a browser tab).
2. Pushed: r4 to r8 and backend B1 are on origin/full-structure (checked 2026-11-27: origin is at `5a3e90b`, B1 item 6). Later commits stay local until the owner pushes. Claude Code does not push.
3. Done 2026-11-29: r9 installed on the S23 and all 4 "S23 checks for r9" PASS. r9 is pushed to GitHub.
4. Decide on photo metadata: image_picker does not remove EXIF/GPS, so r5 removes it with the app's own code (`mobile/lib/photos/image_metadata.dart`, no package). Keep this, or approve a package instead.
5. Real label reading (OCR) is decided (2026-11-23): it comes after backend B4 (ML Kit for English first, Tesseract later for Malayalam). Scan stays a demo until then.
6. Backend B1 is pushed (`5a3e90b`). Backend B2 (login) is done but local only: commits `c6ad893` (S1 file) and `573e642` to the B2 docs commit. Check it with `backend/README.md` ("Log in (B2)"), then push when ready. Before Play / App Store review, switch on the reviewer number in `backend/.env` yourself (README explains).
7. Store readiness S1: `docs/tasks/S1_STORE_READINESS.md` (committed `c6ad893`, app side only). The owner decides when to run it.
8. Backend B3 (resident house data, household, photos) is done but local only: commits `e219e2d` (item 1) to the B3 docs commit. Check it with `backend/README.md` ("House data (B3)"), then push when ready.
9. Photo orientation DECIDED (owner, 2026-11-30, option A): the server keeps ONLY the JPEG EXIF Orientation value (tag 0x0112) and removes everything else (built in B4 item 2).

## State
- Branch `full-structure` (pushed up to r8, `fe67570`): all designed screens built with demo data (resident flow, registration GPS -> pin -> details -> review -> ID, household, settings, delivery app with matcher and maps hand-off, admin under /admin). 488 tests pass (r8).
- **Tested on the S23 (owner, 27 Nov 2026, build r8):** r3 to r8 are tested on the S23 Ultra, except the items listed as not tested in "S23 test results 27 Nov 2026" below. The 15 GPS tests are still NOT TESTED.
- Known gaps: label reading (Scan, demo until after backend B4), QR scanning, live distance on Last 50 metres, real masked calls (demo only), offline detection and admin login are demo stand-ins or not built; the camera is real since r4 (photos stay in memory for the session only, metadata removed since r5); delivery photos come from the resident only on the same phone (demo link; the backend links them later); Malayalam only on Welcome (draft, needs native review); resident-delivery consent link needs the backend; Navigate shows no distance (no current position on that screen).
- `house_map_screen.dart` is not reachable from any live route (legacy).
- Delivery partners sign in from Welcome ("Delivery partner? Sign in here") -> Log in (partner: password, or OTP instead, or Forgot password; first time: "Set your password") -> DeliveryList, skipping Consent and HomeNew. The mode is remembered on the phone (shared_preferences, one flag) until Log out, which returns to Welcome.
- Build label (bottom of Welcome and Settings): `full-structure · 2026-11-27 · r9`.
- r9 (S23 offline bugs; task docs/tasks/R9_OFFLINE_MESSAGES.md; frontend only, no new packages):
  - Suggestions offline: "Press Search to look it up" now shows 4 s after a suggestion request starts without a reply (at most 4.5 s after the last keystroke), and also at once when the request fails at once. Likely cause: offline the request can hang (no DNS) instead of failing; the hint then waited for the 500 ms pause + 1 s spacing + 8 s timeout (up to 9.5 s). The other suspects (keyboard, later keystroke, empty list area) were checked by tests and were fine.
  - Map tiles offline: new shared `OsmTileWatch` (`lib/maps/osm_tiles.dart`) on the entrance pin, Navigate and Delivery house. Cause: flutter_map's tile requests had no time limit (no DNS: no error ever arrives), and some network errors ("connection closed") became blank tiles without an error. Now the message shows on any tile failure, or after 5 s with no tile loaded (also when no tile ever loaded), and hides again when a tile loads; a hanging request is stopped after 20 s. On the entrance pin the message sits at the top of the bottom panel (under the search bar while typing): over the short map area it covered the pin and blocked the drag.
  - 511 tests pass. **S23: all 4 r9 checks PASS (owner, 2026-11-29).** Both offline bugs fixed.
- **Backend B1 (2026-11-27, local, not pushed):** PostgreSQL 17 + PostGIS 3.7.0 in Docker (`geopost-db`, 127.0.0.1:5433, volume `geopost_pgdata`), FastAPI app in `backend/app/` with `GET /api/v1/health` (build `full-structure · 2026-11-27 · B1`), Alembic migration `0001` (users, houses, household_members, delivery_partners, parcels, append-only access_log), fake dev seed (`python -m app.seed`, one resident per house, +999 numbers, points in the sea near 0°, 0°). `backend/tool/check.sh` 69 tests PASS. Not connected to the app; no login yet. NOT TESTED: Raspberry Pi, phone access, restart after a Mac reboot, backups. Details: AGENTS.md "Backend B1".
- **Backend B3 (2026-11-29, local, not pushed):** the resident's own house data on the server: register, read, edit (any change -> pending; House ID and QR never change), landmarks, delivery/calls choices, household members (only last 4 digits stored), gate and house photos (raw JPEG/PNG body, max 5 MB, metadata removed again on the server, files in `backend/storage/photos/` named by random IDs, git-ignored), delete a house (password). One rule decides access (owner / id_and_entrance / id_only); another resident's house always answers 404. Console: `verify-house`, `clean-photos`. Migration `0004`. Build label `full-structure · 2026-11-29 · B3`. `backend/tool/check.sh` 661 tests PASS. The app is NOT switched to the server yet. Details: AGENTS.md "Backend B3".
- **Backend B2 (2026-11-27, local, not pushed):** login on the server: signup (resident only), password log-in, OTP log-in, reset, partner first-time set-up, change password, logout, `GET /api/v1/me`, `DELETE /api/v1/me` (account deletion). Argon2id passwords (argon2-cffi 25.1.0), opaque session tokens (only hashes stored; residents 30 days, partners/admins 12 h), rate limits in PostgreSQL, approved partner list and admins via `python -m app.manage`, reviewer test number (off). Migration `0002`. No real SMS: in dev the code is written in the server window. Build label `full-structure · 2026-11-27 · B2`. `backend/tool/check.sh` 235 tests PASS. The app is NOT switched to the server yet. Details: AGENTS.md "Backend B2".
- Pre-commit check: `mobile/tool/check.sh` (all tests + analyze; fails on any error/warning/info except the two known `unnecessary_underscores` infos).
- r8 (owner decision 2026-11-24, replaces r7's code-only sign-in; task docs/tasks/R8_PASSWORD_STANDARD_SIGNIN.md; frontend only, demo data, no new packages):
  - Welcome: "Create account" (primary) + "Log in" (outline) + "Delivery partner? Sign in here" (Malayalam button texts are drafts).
  - Log in: Mobile + Password (Show/Hide), "Log in", "Forgot password?", "Log in with OTP instead", "New here? Create account". Failed log-in: "Wrong mobile number or password." only. Demo: any password of 8+ characters.
  - Sign up: mobile -> Otp -> "Create your account" (name, password, confirm) -> Consent -> HomeNew. Rules checklist: 8+ characters, a letter, a number; button disabled until the rules pass and both match. The name becomes the Profile name.
  - Forgot password: mobile -> Otp -> "Set a new password" -> "Password changed" -> Home.
  - Settings > "Change password" is back (current + new + confirm; demo: current must be 8+ characters).
  - Delivery partner: same Log in screen without "Create account"; "First time? Set your password" -> mobile -> Otp -> "Set your password" -> Today.
  - Passwords: never logged, never in a route, never in shared_preferences or files, never in error text; the demo keeps nothing. Every AutofillGroup still closes with "cancel".
  - 488 tests pass. **NOT TESTED on the S23.**
  - Note for backend B2: passwords are hashed on the server (Argon2); log-in attempts are rate-limited; OTP is still used for sign-up, reset, the first-time partner set-up and "Log in with OTP instead". First-time partner set-up only for numbers on the hub's approved list.
- r7 (owner feedback 2026-11-24; task docs/tasks/R7_OWNER_FEEDBACK.md; frontend only, demo data, no new packages):
  - (Replaced in r8.) Sign-in by one-time code only: Login has the mobile number and "Send code" (both modes); password, "Forgot password" and "Log in with a one-time code" removed. Owner addition: Welcome has ONE button "Continue with mobile number"; resident Login "Enter your mobile number" / "We'll send a 6-digit code. New here? The same code creates your account."; partner line "Only partners added by your hub can sign in." (Malayalam button text is a draft.)
  - Entrance pin: suggestions while typing from the public Photon server (3+ characters, 500 ms pause, max 1 request/s, Kerala bbox, pilot bias, 5 results, cache, typed text never logged). Search key still Nominatim; road chip still Nominatim. Photon failure: "Press Search to look it up".
  - About your house: house name, road, area / locality and PIN (6 digits) required, Continue disabled until valid, hints only after a field was touched. Optional gate photo here (same record as Photo and landmarks). Home "Your house" card: "Gate photo & landmarks" row and "Add gate photo" while none.
  - "Call resident" (demo, masked): resident call consent (About your house checkbox, Settings > Allow calls). Active only for an assigned, open parcel whose resident allowed calls; sheet "Call <first name>? Both numbers stay hidden."; demo message + "Call requested" in Access activity. `CallService` / `DemoCallService`. No dialer, no tel:, no number.
  - 465 tests pass. **NOT TESTED on the S23.**
- r6 (owner decision 2026-11-23 "Safe and legal first"; task docs/tasks/R6_SAFE_SCAN_AUTOFILL.md; frontend only, demo data, no new packages, no OCR):
  - Autofill on the resident's own forms: Login mobile (both modes), Otp code, Profile name, About your house road / area / PIN (house name: no hint). Road, area and PIN get a hint only when the map left them empty (the map's values win). Found while building: Flutter's AutofillGroup by default sends finishAutofillContext(shouldSave: true) when the screen closes, so every group now uses onDisposeAction: cancel; a test fails if any group or call could ask Android to save.
  - No autofill, no suggestions, no autocorrect, no keyboard learning: Add member and Edit member (name, mobile), delivery Search box, the five What we read fields. Today's search box and Scan's "Type or search" are buttons that open Search, and Proof has no text field, so there was nothing to change there (tests check they stay that way).
  - "Save this match?" sheet after Best match > Open this house: Save match (parcel gets a "Label checked" chip on Today and Delivery house; only parcel, house and time kept, in memory) or Don't save (nothing kept). Both open Delivery house. The read label text is cleared on every exit from the scan flow (Close camera, phone back, Scan again / Back to camera, Save, Don't save). Scan shows "Photo and label text are not kept. Only the match is saved." under the shutter. Tests check no label text reaches logs or shared_preferences.
  - 433 tests pass. **NOT TESTED on the S23.**
- r5 (delivery partner v2 + resident photo screen, owner designs 19 Nov 2026):
  - Delivery: Today (progress, Scan, search box, filters, nearest-first cards), new Search (/delivery/search; last-4 phone rule), Scan (dark, toggles, field boxes; label reading still DEMO), What we read (High/Check, Malayalam original), Best match (5-check matcher, Strong >= 4 / Maybe 2-3), Delivery house (route line, distance chip, photos, disabled Call resident, Problem), new Last 50 metres (/delivery/house/:id/arrive; demo distance), Proof (photo required; Handed to).
  - Demo data: six parcels today (two done), last 4 phone digits only, Malayalam names are drafts (need native review). The old "locked similar house" matcher logic is gone: only assigned parcels are ever scored.
  - Resident: Photo and landmarks design B (preview, gate + house photo by camera or gallery, suggestion chips); Household/Member detail follow the Profile name.
  - Photo privacy: image_picker copies GPS EXIF into resized photos (Android ExifDataCopier) and keeps metadata on iOS, so the app strips metadata itself (JPEG/PNG; others refused; orientation kept as a minimal EXIF). Tested on a real JPEG fixture.
- r4 (S23 feedback on r3):
  - Entrance pin: with the keyboard open the bottom panel and map buttons hide; search bar and results (max 5, scroll) stay above the keyboard; picking a result or closing the keyboard brings the panel back. Drag pin unchanged.
  - Navigate "Start navigation" uses `lib/delivery/maps_handoff.dart` (same as delivery); "No maps app found…" if none opens. No coordinates shown.
  - Camera (owner approved `image_picker`): gate photo (Photo) and parcel photo (Proof). Photo read into memory, the picker's temp file deleted; session only; no upload; never logged. No Android CAMERA permission (the picker uses the camera app); iOS `NSCameraUsageDescription` added. No path_provider.
  - Owner-only "Edit house details" and "Move entrance pin" on House ID > More options; saving sets "Pending verification" again (House ID and QR token unchanged). New `viewerIsOwner` on the house repository (demo: true).
  - Settings > Profile details is a real screen (name editable, in memory; masked mobile, not editable). "Change password" removed. Household still shows the owner as "Rashid Ali (You)" (Household not changed this round).
  - Home: "Register another house" hidden (`kAllowMultipleHouses = false`, route kept). Small decorative house + pin animation on the Your house card (still under reduce motion). The "YOUR HOUSE" badge row now wraps instead of overflowing on 360 px (10 px overflow found by the new test; existed before r4).
- r3 (S23 feedback on r2): OSM entrance pin is now a marker ON the map — zoom/pinch/pan never move the point; only hold-and-drag does; My location and search results move it; Confirm saves the pin's point. Hint "Hold and drag the pin to your gate." **The Google picker (switched off) was left as a fixed centre pin**: making it drag-based needs a different camera/marker setup and new test fakes, so it was not "simple"; do it only if Google is ever turned on.
- r3 household: relationship emoji (decoration only); Member detail has no Email row; "Edit details" works (name, optional mobile, relationship, access; owner cannot change own relationship/access); Add member says "Add member"/"Member added" without a mobile and "Send invite"/"Invite sent" with one.
- Emulator note (r3): with no DNS on the emulator, OSM tiles stayed blank and the "tiles could not load" banner did not appear within ~12 s (it did appear with the network fully off in Part A). Watch for this on the S23.
- GPS test sheet: all 15 stay NOT TESTED until rerun on the S23.

## S23 test results 27 Nov 2026
Owner, Samsung S23 Ultra, build `full-structure · 2026-11-25 · r8`: **58 of 68 checks PASS.**
- PASS: sign-up, log-in, passwords, OTP, forgot and change password, no "Save password?" prompt, GPS and GPS denied, entrance pin (pinch and pan do not move it, drag works), Photon suggestions, Nominatim Search, keyboard layout, gate photo, call checkbox, ID issued, Home, Share, Navigate, owner edits, Profile, Household (all), delivery partner (entry, first-time set-up, password/OTP/forgot, Today, Search incl. full-number refusal, Best match, Save/Don't save, Delivery house, Last 50 metres, Proof, Call resident, calls not allowed, Access activity, mode remembered, Log out), Malayalam Welcome, back button. Satellite button hidden (correct: no Esri key).
- NOT TESTED / skipped: road chip, About your house required fields, map pre-fill, HEIC, Scan toggles, "Delivery completed" text, the 15 GPS tests.
- FAIL (two bugs, both "no feedback when the phone is offline"; task `docs/tasks/R9_OFFLINE_MESSAGES.md`): (1) airplane mode, a new word typed on the entrance pin: nothing under the search box after 10 s (expected "Press Search to look it up"); (2) network off: maps blank and no "Map tiles could not load" message (entrance pin, Navigate, Delivery house).

## S23 checks for r9
Result (owner, 2026-11-29, S23 Ultra, build r9): checks 1-4 all **PASS**. Satellite button still hidden (correct: no Esri key). GPS reading works in airplane mode (expected: GPS needs no internet).
1. Build label at the bottom of Welcome and Settings says `full-structure · 2026-11-27 · r9`.
2. Suggestions offline: airplane mode ON (Wi-Fi off), entrance pin, type a word never typed before and stop. Within about 5 s "Press Search to look it up" shows under the search box and stays until you change the text or press Search.
3. Map tiles offline: network off, open the entrance pin, Navigate and Delivery house. Within about 5 s "Map tiles could not load..." shows on each. On the entrance pin it is in the bottom panel (under the search bar while the keyboard is open); the pin can still be dragged and "Confirm entrance" still works. Network back on, tap Retry: the map loads and the message goes.
4. Quick re-check online: entrance pin search (suggestions while typing, Search key results) and the drag pin (pinch and pan do not move it, hold and drag does).

## S23 checks for r8
1. Build label at the bottom of Welcome and Settings says `full-structure · 2026-11-25 · r8`.
2. Welcome shows "Create account", "Log in" and "Delivery partner? Sign in here".
3. Create account: number -> Send code -> any 6 digits -> "Create your account". The checklist ticks as you type; "Create account" stays grey until the rules pass and both passwords match; a different confirm shows "Passwords don't match". Then Consent -> Home; Settings shows your name.
4. Log in: Show/Hide works; a 5-letter password says "Wrong mobile number or password."; an 8+ character password opens Home. "Log in with OTP instead" also opens Home.
5. Forgot password: number -> code -> "Set a new password" -> "Password changed" -> Home.
6. Settings > Change password: a short current password shows the error; a good one shows "Password changed".
7. Partner: "Delivery partner? Sign in here" shows no "Create account"; password, OTP, "Forgot password?" and "First time? Set your password" all end on Today.
8. After any sign-in or password screen, Android does NOT ask "Save password?" / "Save to autofill?" (the phone may still offer suggestions).

## Open decisions
1. Keep two GPS readings, or reduce to one (the final pin is placed by the resident anyway).
2. Legal review: consent wording (DPDP); Google's terms for a house-entrance registry only if Google is ever turned on.

## Later (decided, not built)
- Suggesting a resident's address from server data (owner decision 2026-11-23): only for the resident's own OTP-verified number, never by name; address text only (the resident still places the pin); only after backend B3 and a DPDP legal check.
- Real label reading on Scan: after backend B4 (ML Kit English first, Tesseract later for Malayalam).
- Self-host Photon with the backend (the public photon.komoot.io server is for development and the small pilot only).
- Masked-calling provider for "Call resident" (both numbers hidden): the owner decides the provider and cost when the backend is built.

## Next steps
1. Delete the old Google key (see "Owner to do").
2. Install the current `full-structure` build on the S23 and run the r8 checks first (see "S23 checks for r8" above), then: Welcome, Create account, OTP (any 6 digits), Consent, GPS, entrance pin (search "Olamathil", Satellite), details, review, ID issued, Household; then log out and use "Delivery partner? Sign in here" -> any 6 digits -> DeliveryList -> Rose Cottage -> Start navigation; close and reopen the app (should open DeliveryList); Log out (should return to Welcome). On the entrance pin: pinch and pan (the point must not move), then hold and drag the pin. Confirm the build label matches the latest report (r8). r7 checks (sign-in part replaced by r8): entrance pin: type 3+ letters (e.g. "Olam") and wait, suggestions appear without pressing Search; tap one, the pin moves; with mobile data off, typing shows "Press Search to look it up"; About your house: Continue stays grey until all four are filled, a 5-digit PIN keeps it grey; Take / Upload a gate photo, Remove; skip the photo and check Home shows "Add gate photo"; the photo added on About your house shows on Photo and landmarks; tick the call checkbox; Settings > Allow calls on/off; partner mode: Palliyal House "Call resident" -> sheet with no digits -> Call shows the demo message and nothing opens the dialer; Kunnath Villa shows "Resident has not allowed calls"; after Complete it shows "Delivery completed"; as the resident, Access activity shows "Call requested". r6 checks: Login and OTP show the phone's suggestions above the keyboard (number, SMS code); Settings > Profile details name suggestion; About your house: with empty road/area/PIN the keyboard offers saved address parts, and a road the map filled in is not replaced; after signing in or saving, Android does NOT ask "Save to autofill?"; Add member / Edit member / delivery Search / What we read: no suggestions above the keyboard, and a name typed there is not suggested later in other apps; Scan shows the "not kept" line under the shutter; Best match > Open this house shows "Save this match?"; Save match -> Delivery house and Today show "Label checked"; Don't save -> no chip; no label photo appears in the Gallery. r5 checks: delivery Today -> Search (name, Malayalam, House ID, last 4 phone; a full number must be refused) -> Scan (toggles) -> What we read -> Best match -> Open this house -> Start navigation -> back in the app on Last 50 metres -> I'm at the gate -> Proof (Complete stays off until a photo) -> Today shows it Done; resident Photo and landmarks: take and upload gate/house photos, chips, preview; then check the photos show on Rose Cottage's Delivery house and Last 50 metres; Profile name -> Household. Earlier r4 checks: r4 checks: entrance pin search with the keyboard open; Navigate > Start navigation; Take a photo on Photo and on Proof (take, cancel); House ID > More options > Edit house details / Move entrance pin (status turns Pending); Settings > Profile details; Home animation (and with Remove animations on).
3. Rerun the 15 GPS tests on the S23 and record real numbers and dates.
4. Backend B3 DONE 2026-11-29 (task `docs/tasks/B3_RESIDENT_HOUSE_DATA.md`, see "Owner to do" 8). Backend B4 STARTED (owner approved 2026-11-30; task `docs/tasks/B4_DELIVERY_DATA.md`): delivery data (assigned parcels only for today in Asia/Kolkata, access ends on complete or problem, every entrance/photo view logged, the owner's access activity), plus the photo rotation fix (option A). Then (owner decides the order): B5 admin website (replaces `app.manage`), switching the app to the server, real SMS (owner chooses the provider and cost).
5. Later (owner says when): merge `full-structure` to main, phone access to the server, the Pi move, backups.

## Links
- Design canvas: https://claude.ai/artifact/8b9bXygKRqmxtgp5Wheqgh
- GPS test sheet: https://claude.ai/artifact/5cFWbgdJ8Z9CLz2jhYx2Ph
- Repo: https://github.com/bunujamal786/geopost-ai (Private)
- Task for this round: docs/tasks/B3_RESIDENT_HOUSE_DATA.md (before it: docs/tasks/R9_OFFLINE_MESSAGES.md, docs/tasks/B2_LOGIN.md, docs/tasks/B1_BACKEND_FOUNDATION.md; app round before: docs/tasks/R8_PASSWORD_STANDARD_SIGNIN.md; store readiness, not run yet: docs/tasks/S1_STORE_READINESS.md)
- Backend how-to: backend/README.md
- Untracked leftover: docs/design/_to_delete_LanguageFirst.html (delete manually).
