# Task A2: the app talks to the server, part 2 (resident house data)

Written in chat on 2026-11-30, after A1 passed all 8 S23 checks the same day.
A1 put sign-in on the server. A2 puts the **resident's house data** on the server
(backend B3 + the activity list from B4 item 9). Delivery partner screens stay demo
until A3.
Read docs/HANDOFF.md, AGENTS.md ("Round A1", "Backend B3", "Backend B4" item 9),
backend/README.md "House data (B3)" and the activity part of "Delivery data (B4)",
docs/tasks/A1_APP_LOGIN_ON_SERVER.md (rules and the api/ code it added) first.

## Rules for this round (same as A1)
- Branch `full-structure`. Do NOT push. One commit per item. Add files BY NAME only.
- Before EVERY commit: `mobile/tool/check.sh` AND `backend/tool/check.sh` pass.
- Backups before editing an existing file (`backups/a2-<item>-<time>/`, outside Git).
- NO new packages (app or backend). If something truly needs one, stop and ask.
- Never open, print, copy or log `backend/.env`. No new `.env` line.
- Tokens, passwords, OTP codes: as A1 (memory only, never logged).
- Phone numbers: never logged; last 4 digits only on screen. Member mobiles go to the
  server as `+91…` in the JSON body only; the server keeps only the last 4.
- House data (address, pin, note, landmarks, photos): **memory only** in the app. No
  files, no shared_preferences, no disk cache, never in logs, routes or error text.
  Everything is cleared on Log out (shared phones).
- GPS readings: sent to the server when the app has them; never shown (the server
  never returns them).
- **Demo mode stays the default.** With no `API_BASE_URL` the app behaves exactly as
  A1 demo (all existing tests keep passing unchanged).
- Do not change the r8 screens' texts, flow or rules, the map rules, the drag pin, the
  three separate location values, or the delivery partner screens (A3).
- Backend: only small fixes if the app truly needs them (say why in the commit); no
  new endpoints unless listed here.
- If something blocks you, stop and tell the owner in simple English.
- Claude usage limit: it is always safe to stop between items; if you stop mid-item, say
  which files are unfinished.

## Owner decisions this file uses (defaults; the owner can change them later)
- **Which house opens:** after a resident logs in, the app reads `GET /houses`. None ->
  the normal register flow (Consent -> GPS -> entrance pin -> details -> review).
  One or more -> Home with the **most recently created** house. (A house picker for
  people with 2-5 houses comes later; "Register another house" still works and opens
  the new house.)
- **Members:** a member only sees a house after their account is linked (not in A2,
  B3 "Not in B3"). So in A2 the S23 tests use the owner account only.
- **Photos:** uploaded to the server right after Take / Upload (the existing
  EXIF-orientation-only rule from B4 item 2 stays); shown by downloading the bytes
  into memory. Over 5 MB -> the server's `photo_too_large` -> one short text.
- **Things the server does not have yet stay as today's "not available" behaviour**
  (no fake success): notifications list (empty in server mode, existing empty state),
  share link (`HouseUnavailableException`), active delivery links + Revoke all,
  Report wrong location. List each one in the report.
- **Offline / server down:** the A1 text "Can't reach the server. Check your
  connection and try again." plus a Try again button where a screen cannot load. No
  stale copy is shown (nothing is cached on disk).
- Server mode Settings line becomes: "House data uses the test server. Delivery data is
  still demo." (removed in A3).

## Items (one commit each)

### Item 1: this task file + docs
- Commit this file as `docs/tasks/A2_RESIDENT_HOUSE_ON_SERVER.md`.
- docs/HANDOFF.md: A1 **S23 PASS 8/8 on 2026-11-30** (Mac 192.168.1.12, S23
  R5CW238YGVZ; test 4c lock = 15 minutes; flutter's "VM Service" retry messages in
  profile mode are harmless). A2 started. Next steps also list:
  - A3 delivery on the server (fixes "partner mode after reopening" from A1).
  - **R10 (owner idea 2026-11-30): real label scan + name match.** Scan reads the
    label (ML Kit English first, Tesseract later for Malayalam; needs owner approval
    for the package), matches the parcel on today's list, shows the name and the
    "Call resident" button. The number on the label is used only to match: never
    shown, never dialled; calls only if the resident allowed them, through a masked
    number (provider + cost: owner decision).
- If AGENTS.md / HANDOFF.md have uncommitted owner edits, keep them exactly and commit
  them here; say so in the commit message.

### Item 2: clean-up of the old emulator calls
- A1 found `http://10.0.2.2:8000` / `http://127.0.0.1:8000` calls to
  `/api/v1/geocoding/search` and `/geocoding/reverse` in `mobile/lib/main.dart`,
  `mobile/lib/maps/house_map_screen.dart`, `mobile/lib/data/geocoding_backend.dart`,
  plus the old file `mobile/lib/main_backup.dart`. **The backend has no geocoding
  route**, so these never worked.
- Check which of them any live screen or test reaches. Remove the unused code
  (`git rm` for whole files, e.g. `main_backup.dart`) and any unused `apiBaseUrl`.
  If one is still reached, make it use `ApiConfig` (server mode) or turn it off (demo)
  and explain. Report exactly what was removed.
- Afterwards: `grep -rn "http://" mobile/lib` shows no hard-coded server address.

### Item 3: read the house from the server
- `mobile/lib/api/house_api.dart` (or similar): JSON <-> app models for `GET /houses`,
  `GET /houses/{id}` (owner view and member views). Map: `status` `verified` ->
  `reviewedByPilotTeam`; `pending` / `needs_retake` -> the app's existing texts (if a
  needed text is missing, add ONE short text and list it); `entrance_source` ->
  `EntranceSource`; road/area/pin -> short and full address as the demo builds them.
- `mobile/lib/data/server_house_repository.dart` implements `HouseRepository`
  (`isDemo` false; `viewerIsOwner` from the server's view). Loading + error states on
  Home / House ID with the A1 network text + Try again.
- After a resident logs in (or signs up and reaches Consent) the app loads the houses
  and opens Home or the register flow as above. Log out clears all house data.
- Tests (MockClient): owner view, `id_and_entrance` and `id_only` views (no pin / photos
  shown for `id_only`), empty list -> register flow, 404 `not_found`, network error,
  nothing from the house in captured `debugPrint`.

### Item 4: register and edit the house on the server
- `ServerRegistrationRepository`: `submit()` -> `POST /houses` with house_name, road,
  area, pin_code, entrance (the resident's pin), optional `inside_reading` /
  `entrance_reading` (all four values or none), entrance_note, landmarks,
  delivery_consent, calls_allowed. `saveHouseEdit()` -> `PATCH /houses/{id}`
  (status goes back to pending; House ID and QR stay, as today).
- Errors -> existing texts: `invalid_request` with `fields` (highlight the field, never
  repeat the value), `too_many_houses`, `owner_only`, `network`.
- Tests: the JSON body exactly (three location values separate; no GPS keys when the
  app has no reading); edit keeps the House ID; each error.

### Item 5: landmarks and the two choices
- `saveLandmarks` -> `PUT /houses/{id}/landmarks`; Settings / register choices ->
  `PUT /houses/{id}/choices` (`delivery_consent`, `calls_allowed`). The app's
  `LandmarkRules` stay; the server's 422 is mapped to the same texts.
- If a save fails, the screen shows the old value again (no silent mismatch).
- Tests: success, 422, `owner_only` for a member, network (old value comes back).

### Item 6: household and activity
- `ServerHouseholdRepository`: members `GET/POST/PATCH/DELETE
  /houses/{id}/members…` (mobile optional; `access` `id_only` / `id_and_entrance`;
  `full` never sent); errors `too_many_members`, `invalid_access`, `owner_row`.
- `events` from `GET /houses/{id}/activity?days=30` (newest first), mapped to the
  existing access-activity texts. `logNavigationStarted` / `logCallRequested` do
  nothing on the resident side in server mode (the server logs them from the partner
  side, B4).
- Tests: add with and without mobile (only last 4 shown), edit, remove, the owner row
  cannot be removed, activity mapping, no full number anywhere in output.

### Item 7: gate and house photos on the server
- Take / Upload -> `PUT /houses/{id}/photos/{gate|house}` (raw JPEG/PNG body);
  shown via `GET` into memory (`SessionPhotos`); Remove -> `DELETE`. `hasEntrancePhoto`
  and "Add gate photo" on Home follow the server.
- Errors: `photo_too_large` (413), `unsupported_photo` (415), `network` -> short texts.
- Photos never written to files or the gallery (as today). Cleared on Log out.
- Tests (MockClient): upload body + content type, download shown, delete, each error.

### Item 8: wire it in, label + docs
- When `ApiConfig.baseUrl` is set, `createRouter` uses the three server repositories
  above; delivery and admin stay demo.
- Settings: the masked number in server mode comes from `GET /me` (A1 limit fixed).
  The server-mode Settings line changes to the text in "Owner decisions".
- App build label -> `full-structure · <date> · A2` (` · server` in server mode).
- docs/HANDOFF.md: state + "S23 checks for A2" (below). AGENTS.md: "Round A2" (what,
  commits, test counts, texts added, NOT TESTED). FLOW.md: one line that resident house
  data uses the server when `API_BASE_URL` is set.
- S23 checks for A2 (copy into HANDOFF):
  1. `backend/tool/run_lan.sh` running (only one server: `lsof -nP -iTCP:8000
     -sTCP:LISTEN` shows one line); app with `--dart-define`; label ends `A2 · server`.
  2. Log in with the A1 test account (no house yet): the register flow opens. Register
     a house (GPS, entrance pin, details, review): a real House ID `GP-…` appears,
     status pending.
  3. Close the app fully, open it, log in: Home shows the **same** house and House ID
     (it came from the server, not the phone).
  4. On the Mac: `.venv/bin/python -m app.manage verify-house --code GP-… --status
     verified`; log out + in: the house shows Verified.
  5. Edit house details and move the entrance pin: status goes back to pending; House ID
     stays.
  6. Landmarks: add 2, remove 1, log out + in: the list is kept. Settings > Allow calls
     on/off: kept after log out + in.
  7. Household: add a member with a number (only last 4 shown) and one without; edit;
     remove. Access activity shows the events.
  8. Gate photo: take one; log out + in: it is still there (from the server). Remove it:
     Home shows "Add gate photo".
  9. Log out: nothing of the house is visible; log in as a **different** new account:
     it sees no house of the first account (register flow opens).
  10. Server off: Home shows "Can't reach the server…" with Try again; no freeze.
  11. Demo build (no `--dart-define`) still works exactly as A1 demo.

## Report at the end (simple English)
Commits, test counts for both checks, the exact commands, what the owner tests on the
S23 (list above), texts added, what was removed in item 2, the "not available yet"
features, and anything NOT done or NOT TESTED.

## Not in A2 (later)
- A3: delivery partner screens on the server (then the Settings demo line goes away;
  partner mode after reopening).
- Linking an invited member's number to their account (owner decision), house picker
  for 2-5 houses, notifications, share links, report wrong location on the server.
- R10 real label scan; real SMS; masked calls; staying signed in
  (`flutter_secure_storage`); HTTPS; the Pi + Cloudflare Tunnel; B5 admin website.
