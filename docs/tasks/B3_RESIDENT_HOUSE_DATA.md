# Task B3: the resident's own house data on the server (houses, household, photos)

Written in chat on 2026-11-29 after the owner said "backend. now" (approval for B3).
This file is the full task. Read docs/HANDOFF.md, docs/design/FLOW.md (registration,
owner edits, Household, Photo and landmarks), AGENTS.md ("Backend B1", "Backend B2") and
docs/tasks/B2_LOGIN.md first.

## Goal
A signed-in resident can register a house, read and edit their own house, manage the
household, set the delivery and call choices, and store a gate photo and a house photo,
all on the server. One resident can NEVER see or change another resident's house.
NO change to the Flutter app in this round (the app is switched to the server later).
Delivery partners get nothing new in B3 (that is B4). Still 127.0.0.1 only.

## Rules for this round (same as B2, plus the new ones)
- Branch `full-structure`. Do NOT push. One commit per item. Add files BY NAME only.
- Before EVERY commit: `mobile/tool/check.sh` AND `backend/tool/check.sh` pass.
- Backups before editing an existing file (copy to `*.bak-b3` outside Git, or rely on the
  clean Git tree and say so in the report).
- Never open, print, copy or log `backend/.env`. B3 needs NO new `.env` line (defaults
  live in `config.py`); if you think one is needed, stop and ask.
- NO new Python packages. In particular: no Pillow, no python-multipart, no image
  library. Photos are sent as the raw request body (see item 7) and cleaned with the
  standard library. If something truly cannot be done without a package, stop and ask.
- Coordinates (entrance pin, GPS readings) and phone numbers: never in logs, URLs,
  query strings, error text, `access_log` details or test output. They travel only in
  JSON bodies and in JSON answers to people allowed to see them.
- Phone numbers: last 4 digits only in any answer or log; a full number may come IN
  (request body) but only the last 4 digits are stored for household members.
- Another person's house always answers 404 `{"error":"not_found"}` (never 403), so the
  API does not reveal that a house exists.
- Tests on `geopost_test` only; no sleeping (fake clock); photo tests use a temporary
  folder, never the real photo folder.
- If something blocks you, stop and tell the owner in simple English.

## Owner decisions this file uses (defaults; the owner can change them later)
- Who sees what (matches the app's Household screen):
  - Owner: everything, and the only one who can change anything.
  - Member with `id_and_entrance`: House ID, name, address, entrance pin, entrance
    note, landmarks, gate and house photos. Cannot change or share.
  - Member with `id_only`: House ID, name and address only (no pin, no note, no
    landmarks, no photos).
  - `full` (exists in the DB from B1): the members API refuses to set it
    (422 `invalid_access`); an existing `full` row is treated like `id_and_entrance`.
  - A member only "sees" a house when their household row has `user_id` set. Linking an
    invited number to a new account is NOT in B3 (needs an owner decision on how the
    number is matched without storing it; see "Not in B3").
- Registration: a new house is `pending` verification. Editing details or moving the
  entrance sets it back to `pending`; the House ID and QR token never change.
- House ID: `GP-XXX-XXX-XXX` from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (no 0/O/1/I), made
  with `secrets`, retried on a clash.
- Limits: max 5 houses per resident, max 10 household members per house (owner row
  included), max 6 landmarks of max 40 characters (same as the app's `LandmarkRules`,
  case-insensitive duplicates refused).
- Text rules (same as the app): house name 1-60, road 1-80, area 1-80 characters after
  trim; PIN exactly 6 digits, first digit 1-9; entrance note 0-200; member name 1-60.
- Location: the three values stay separate (CLAUDE.md): `inside` GPS reading and
  `entrance` GPS reading (both optional, each = point + accuracy in metres 0-1000 +
  captured time, not in the future by more than 5 min) and the resident-confirmed
  entrance pin (required). `entrance_source` is `resident_confirmed` unless the app says
  `gps_reading`; a hand-placed pin is never stored as a GPS reading. Latitude -90..90,
  longitude -180..180 (a pilot-area check comes later).
- Photos: kinds `gate` (main) and `house` (optional), one of each per house (a new
  upload replaces the old one). JPEG or PNG only, max 5 MB. The server removes metadata
  again even though the app already does (JPEG: drop APP1-APP15 and COM segments;
  PNG: keep only IHDR, PLTE, IDAT, IEND, tRNS, gAMA, cHRM, sRGB; drop everything else,
  e.g. eXIf, tEXt, zTXt, iTXt, tIME). Anything that does not parse cleanly: 415
  `{"error":"unsupported_photo"}`. Files are stored outside Git under
  `backend/storage/photos/` (setting `PHOTO_DIR`, default that folder), named by a
  random UUID, never by House ID, name or phone.

## Items (one commit each)

### Item 1: this task file + docs
- Commit this file as `docs/tasks/B3_RESIDENT_HOUSE_DATA.md`.
- AGENTS.md and docs/HANDOFF.md already have UNCOMMITTED owner updates from 2026-11-29
  (S23 checks for r9: all 4 PASS; r9 pushed). Keep them exactly and commit them in this
  item; say so in the commit message.
- docs/HANDOFF.md "Next steps": B3 started (owner approved 2026-11-29).
- `.gitignore`: add `backend/storage/`.

### Item 2: migration 0004 + seed fix
New Alembic revision `0004`, upgrade AND downgrade, plain SQL like 0001-0003.
- `houses`: add `inside_point geography(Point,4326)`, `inside_accuracy_m real`,
  `inside_captured_at timestamptz`, `entrance_gps_point geography(Point,4326)`,
  `entrance_gps_accuracy_m real`, `entrance_gps_captured_at timestamptz` (all nullable;
  CHECK: each reading's three columns are all NULL or all set; accuracy 0-1000),
  `entrance_source` enum (`resident_confirmed`, `gps_reading`) NOT NULL default
  `resident_confirmed`, and CHECKs for the text lengths above (PIN first digit 1-9).
- New enum `photo_kind` (`gate`, `house`) and table `house_photos`: id uuid, house_id ->
  houses ON DELETE CASCADE, kind, file_name (unique, UUID text only, CHECK format),
  content_type (`image/jpeg` / `image/png`), bytes (1..5242880), sha256, uploaded_by ->
  users ON DELETE SET NULL, created_at; UNIQUE (house_id, kind).
- Seed (`app/seed.py`): every household_members row with a `user_id` gets
  `phone_last4` = the last 4 digits of that user's +999 number; rows without a user keep
  fake digits that match NO seed user. Every seeded house gets an owner member row
  (relationship `owner`, access `full`, user_id = owner) if it lacks one. Still safe to
  rerun. Fake seed points stay in the sea near 0°, 0°.
- Tests: upgrade/downgrade; the reading CHECK (partial reading refused); UNIQUE
  (house_id, kind); deleting a house deletes its photo rows; seed last-4 digits match.

### Item 3: read API with access rules
- `backend/app/houses/access.py`: one function that, for (user, house_id), returns
  `owner` / `id_and_entrance` / `id_only` / None. Every house endpoint uses it. None ->
  404 `not_found`. Only active residents (role `resident`) use these endpoints;
  partners and admins get 403 `wrong_role`.
- `GET /api/v1/houses`: houses I own plus houses where I am a linked member, each with
  `id`, `house_code`, `house_name`, `address` (road, area, pin), `my_access`,
  `verification_status`. No points in the list.
- `GET /api/v1/houses/{id}`: fields allowed by my access (see "Who sees what").
  Owner and `id_and_entrance` get `entrance: {lat, lon}` (5 decimals), note,
  landmarks, `photos: {gate: bool, house: bool}`; the owner also gets
  `delivery_consent`, `calls_allowed`, `entrance_source`, `has_inside_reading`,
  `has_entrance_reading`, `qr_token`. GPS reading points are NEVER returned (they are
  for the pilot team's checks only).
- Tests (the most important tests of B3): resident A gets 404 on B's house for every
  endpoint and method in this task (a parametrised test that walks the router so new
  endpoints are covered automatically); `id_only` member sees no entrance, note,
  landmarks or photos; `id_and_entrance` member sees them but cannot change anything
  (404 for writes is wrong here: they get 403 `owner_only` because they know the house);
  partner and admin tokens get 403 `wrong_role`; no coordinates in captured logs.

### Item 4: register and edit a house
- `POST /api/v1/houses` `{house_name, road, area, pin_code, entrance: {lat, lon},
  entrance_source?, entrance_note?, landmarks?, inside_reading?, entrance_reading?,
  delivery_consent, calls_allowed}`: validates the rules above (422 with
  `{"error":"invalid_request","fields":[...]}` naming fields, never echoing values);
  creates the house (`pending`), the owner member row, the House ID and QR token;
  sets `*_changed_at` for the two choices. 6th house -> 409 `too_many_houses`.
  Returns the owner view (201).
- `PATCH /api/v1/houses/{id}` (owner): details (name, road, area, PIN, note) and/or
  entrance (point, source, readings). Any change -> `pending`. House ID and QR token
  unchanged. Empty body -> 422.
- `python -m app.manage verify-house --code GP-… --status verified|needs_retake|pending`
  (dev + local DB only, like B2's commands): the pilot team's stand-in until B5.
- access_log (actor = user, details WITHOUT points, phone or free text): `house_registered`,
  `house_details_changed`, `entrance_moved`, `house_verification_changed` (actor NULL).
- Tests: happy path; every validation rule; 5-house limit; edit sets `pending` and keeps
  House ID + QR token; a hand-placed pin with `entrance_source` missing is stored as
  `resident_confirmed`; a partial GPS reading is refused; House ID format and no clash
  (force a clash with a fake generator).

### Item 5: landmarks and the two choices
- `PUT /api/v1/houses/{id}/landmarks` (owner) `{landmarks: [...]}`: replaces the list
  (rules above). access_log `landmarks_changed` (count only, never the text).
- `PUT /api/v1/houses/{id}/choices` (owner) `{delivery_consent?, calls_allowed?}`:
  each changed value updates its `*_changed_at`. access_log `delivery_consent_changed`
  / `calls_allowed_changed` with details `{"value": true|false}`.
- Tests: rules, duplicates, limits; changed_at moves only when the value changes;
  members get 403 `owner_only`; strangers 404.

### Item 6: household members
- `GET /api/v1/houses/{id}/members` (owner, or any linked member):
  `[{id, name, relationship, access, phone_last4, status, is_owner}]`; `status` is
  `invited` when a number is stored but no account is linked, else `active`. A member
  with `id_only` sees names and relationships only (no last-4 digits).
- `POST /api/v1/houses/{id}/members` (owner) `{name, relationship, access, mobile?}`:
  `mobile` optional (children, elders); if given it must be a valid app number
  (B2 rules) and only its last 4 digits are stored. Relationship `owner` refused.
  11th member -> 409 `too_many_members`.
- `PATCH .../members/{member_id}` and `DELETE .../members/{member_id}` (owner): the
  owner row cannot be deleted, and its relationship and access cannot change (409
  `owner_row`). A member from another house -> 404.
- access_log `member_added` / `member_changed` / `member_removed` (no name, no digits).
- Tests: full number never stored (check the table and the logs); limits; owner row
  rules; member of house A cannot be changed through house B's URL; `full` refused.

### Item 7: photos
- `PUT /api/v1/houses/{id}/photos/{kind}` (owner): body = the raw image bytes with
  `Content-Type: image/jpeg` or `image/png` (no multipart). Read the body with a hard
  5 MB cap while streaming (413 `photo_too_large`, stop reading at the cap). Check the
  magic bytes, clean the metadata (rules above) with code in
  `backend/app/houses/photo_clean.py` (standard library only), write to a temp file in
  `PHOTO_DIR`, then rename into place, then commit the row; on any failure no file and
  no row stay behind. Replacing deletes the old file after the commit.
- `GET /api/v1/houses/{id}/photos/{kind}` (owner and `id_and_entrance`): the cleaned
  bytes with the stored content type, `Cache-Control: private, no-store`. Missing ->
  404 `not_found`.
- `DELETE /api/v1/houses/{id}/photos/{kind}` (owner): 204, file removed.
- access_log `photo_added` / `photo_removed` with details `{"kind": "gate"}`.
- Tests: a JPEG with EXIF GPS and a PNG with eXIf/tEXt chunks come back with that data
  gone (check the bytes) and still parse; HEIC, GIF, a renamed text file, a truncated
  JPEG -> 415; 5 MB + 1 byte -> 413 without reading the rest; replace leaves exactly one
  file; `id_only` member gets 404 for GET; file names hold no House ID or phone.

### Item 8: delete a house, account deletion, orphan clean-up
- `DELETE /api/v1/houses/{id}` (owner) `{password}` (same check as `DELETE /me`):
  deletes the house (members, parcels, photo rows by cascade) and then its photo files.
  access_log `house_deleted` (links become NULL as in B2).
- `DELETE /api/v1/me` (B2): also removes the photo files of the deleted houses after the
  transaction commits.
- `python -m app.manage clean-photos [--dry-run]`: removes files in `PHOTO_DIR` with no
  `house_photos` row and rows whose file is missing; prints counts only.
- Tests: after house deletion and after account deletion no file and no row remain;
  wrong password -> 400 and nothing deleted; clean-photos dry run deletes nothing.

### Item 9: label + docs
- Backend build label -> `full-structure · <date> · B3`.
- `backend/README.md`: a "House data (B3)" section with beginner `curl` examples
  (register a house with fake values near 0°, 0°, read it, add a member, upload a gate
  photo with `--data-binary @gate.jpg -H "Content-Type: image/jpeg"`, verify-house,
  delete). Fake numbers only (`+99900000099` style).
- AGENTS.md: new "Backend B3" section (what, commits, test counts, NOT TESTED).
- docs/HANDOFF.md: state + next step B4.

## Report at the end (simple English)
Commits (hash + title), test counts for both checks, the health response, a short dev
walkthrough you actually ran on the main DB (register, read as owner, read as another
resident = 404, upload a photo, delete), anything NOT done or NOT TESTED, and the exact
commands the owner runs to check it himself.

## Not in B3 (later)
- Linking an invited member's number to their account (owner decision needed: e.g. a
  keyed hash of the number kept only until the invite is accepted).
- Share links ("Share" screen), access activity screen data, notifications.
- B4: delivery data (assigned parcels only, access ends on complete, every view logged,
  delivery partners see the gate/house photos of assigned houses), parcel proof photo.
- B5: admin website (replaces `app.manage`, including verify-house).
- Pilot-area check for points, photo storage on the Pi + backups, HTTPS, phone access.
- Switching the Flutter app to the server; suggesting a resident's address from server
  data (after B3 + a DPDP legal check).
