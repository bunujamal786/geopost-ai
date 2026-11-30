# Task B4: delivery data on the server (assigned parcels only, access ends, every view logged)

Written in chat on 2026-11-30 after the owner said "next" to "say start B4" (approval for
B4). This file is the full task. Read docs/HANDOFF.md, docs/design/FLOW.md ("Delivery
partner", "Start navigation", "Masked calls"), AGENTS.md ("Backend B2", "Backend B3") and
docs/tasks/B3_RESIDENT_HOUSE_DATA.md first.

## Goal
A signed-in, approved delivery partner can see ONLY the parcels assigned to them for
today, open the delivery house of an open parcel (entrance, note, landmarks, gate and
house photos), log navigation and call requests, upload the proof photo and complete the
parcel or report a problem. Completing or reporting a problem ENDS that partner's access
to the entrance. Every view of a resident's entrance or photos is written to
`access_log`, and the house owner can read their house's access activity.
Plus one small B3 fix: photo rotation (owner choice A, see item 2).
NO change to the Flutter app in this round. NO real masked calls (provider later). Still
127.0.0.1 only.

## Rules for this round (same as B3)
- Branch `full-structure`. Do NOT push. One commit per item. Add files BY NAME only.
- Before EVERY commit: `mobile/tool/check.sh` AND `backend/tool/check.sh` pass.
- Backups before editing an existing file (copy to `backups/b4-<item>-<time>/`, outside
  Git, or rely on the clean Git tree and say so in the report).
- Never open, print, copy or log `backend/.env`. B4 needs NO new `.env` line.
- NO new Python packages (no Pillow, no python-multipart, no timezone package: use the
  standard library `zoneinfo`). If something truly needs a package, stop and ask.
- Coordinates (entrance, the partner's position) and phone numbers: never in logs, URLs,
  query strings, error text, `access_log` details or test output. The partner's position
  is used for one distance calculation and never stored.
- Phone numbers: last 4 digits only, everywhere.
- A parcel that is not assigned to this partner, or a house with no open parcel for this
  partner today, always answers 404 `{"error":"not_found"}`.
- Tests on `geopost_test` only; no sleeping (fake clock); photo tests use a temp folder.
- If something blocks you, stop and tell the owner in simple English.
- Claude usage limit: each item is its own commit, so it is always safe to stop between
  items. If you stop mid-item, say exactly which files are unfinished.

## Owner decisions this file uses (defaults; the owner can change them later)
- Photo rotation (owner, 2026-11-30, option A): the server keeps ONLY the EXIF
  Orientation value (tag 0x0112) of a JPEG and removes everything else. It holds no
  location or personal data.
- "Today" = the date in `Asia/Kolkata`. A partner sees only parcels with
  `delivery_date` = today. An open parcel from an earlier day is not shown (the hub
  reassigns it with `app.manage`).
- An "open" parcel = status `assigned` and `access_ends_at` is NULL.
- Access ends when the partner completes the parcel or reports a problem
  (`access_ends_at = now`). After that the partner gets 410 `{"error":"access_ended"}`
  for that parcel's house, photos, navigation and calls (410, not 404: the app shows
  "Delivery completed"). History still shows names and times.
- The entrance is shown to the assigned partner of an open parcel even when the resident
  did not tick delivery consent (the in-app map with "Show on map"). Consent
  (`houses.delivery_consent`) only gates the maps hand-off ("Start navigation").
- Calls: allowed only for an open parcel whose house has `calls_allowed`. There is no
  masked-calling provider yet: the request is logged and answers
  `202 {"connected": false, "reason": "calls_not_set_up"}`.
- Problem reasons (same as the app's `deliveryProblems`): `wrong_pin`,
  `nobody_answered`, `gate_locked`, `address_mismatch`, `other`. No free text.
  A problem does not change the house's verification status by itself (the pilot team
  decides with `app.manage`).
- Proof photo: required before "complete" (owner decision r5). JPEG/PNG, max 5 MB,
  cleaned like B3 photos. Seen only by the uploading partner (until complete) and the
  house owner. Kept 30 days after completion, then removed by `clean-photos`.
- The resident's access activity shows the partner as first name + hub name (never the
  partner's phone, not even last 4 digits).
- Saved match (r6 "Save match"): only `label_checked_at` is stored on the parcel. No label
  text, no label photo, ever.

## Items (one commit each)

### Item 1: this task file + docs
- Commit this file as `docs/tasks/B4_DELIVERY_DATA.md`.
- docs/HANDOFF.md "Next steps": B4 started (owner approved 2026-11-30); the photo
  rotation decision (option A). If AGENTS.md / HANDOFF.md have uncommitted owner edits,
  keep them exactly and commit them here; say so in the commit message.

### Item 2: photo rotation fix (B3 follow-up, owner choice A)
- `backend/app/houses/photo_clean.py`: for JPEG, read the EXIF Orientation (0x0112) from
  the APP1 segment if present (both byte orders, standard library only). After removing
  all APP1-APP15 and COM segments, if the orientation was 2-8, insert ONE new minimal
  APP1 "Exif" segment holding only IFD0 with that single Orientation entry. Value 1 or
  missing or unreadable: insert nothing. PNG unchanged.
- Tests: a JPEG with GPS + Orientation 6 comes back with Orientation 6 and NO GPS, maker
  or time tags (parse the result); big- and little-endian EXIF; a broken EXIF block is
  dropped without failing the upload; Orientation 1 adds no APP1.

### Item 3: migration 0005 + seed
New Alembic revision `0005`, upgrade AND downgrade, plain SQL.
- `parcels`: add `label_checked_at timestamptz`, `problem_reason` enum
  (`wrong_pin`, `nobody_answered`, `gate_locked`, `address_mismatch`, `other`) nullable;
  CHECKs: status `problem` <-> problem_reason set; status `delivered` -> handed_to and
  completed_at set; access_ends_at set when status is not `assigned`.
- New table `parcel_photos`: id, parcel_id -> parcels ON DELETE CASCADE (UNIQUE: one
  proof photo per parcel), file_name (UUID text, unique), content_type, bytes
  (1..5242880), sha256, uploaded_by -> users ON DELETE SET NULL, created_at,
  `delete_after timestamptz` (NULL until complete, then completed_at + 30 days).
- Seed (`app/seed.py`, still safe to rerun, still fake): today's parcels (Asia/Kolkata)
  for both seed partners, with houses spread at sensible fake distances (about 200 m to
  3 km apart, all in the sea near 0°, 0°): at least one house without delivery consent,
  one with calls not allowed, one parcel for the OTHER partner, one parcel already
  delivered and one from yesterday still `assigned`.
- Tests: upgrade/downgrade; every new CHECK; one proof photo per parcel; deleting a
  parcel deletes its photo row.

### Item 4: hub console commands (stand-in until B5)
`python -m app.manage` (dev + local DB only, last 4 digits only, access_log rows with
actor NULL):
- `add-parcel --house GP-… --partner-phone +… --recipient "…" [--date YYYY-MM-DD]`
  (default today in Asia/Kolkata). Refuses a blocked partner or a non-partner number.
  access_log `parcel_assigned`.
- `reassign-parcel --parcel <id> --partner-phone +… [--date …]`: only an open parcel or
  one with status `problem`; resets status to `assigned`, clears access_ends_at,
  problem_reason and label_checked_at. access_log `parcel_reassigned`.
- `list-parcels [--date …]`: id, House ID, recipient, partner last 4, status. No
  addresses, no points.
- Tests: each command, the refusals, the access_log rows.

### Item 5: partner access rule + Today + History
- `backend/app/delivery/access.py`: one function for (user, parcel_id, now) ->
  `open` / `ended` / None. The user must be role `delivery_partner` with an `approved`
  delivery_partners row (blocked -> 403 `wrong_role`; residents and admins -> 403
  `wrong_role`). None -> 404, `ended` -> 410. Every delivery endpoint uses it.
- `POST /api/v1/delivery/today` `{"from": {"lat":…, "lon":…}}` (`from` optional; it is a
  POST so the position never goes in a URL): today's parcels assigned to me (open AND
  done/problem, so the app can show "n of m done"), each with `parcel_id`, `status`,
  `label_checked`, `recipient_name`, `house_code`, `house_name`, `road`, `area`,
  `pin_code`, `landmarks`, `resident_phone_last4` (owner's last 4, for the matcher),
  and, for OPEN parcels only, `distance_m` rounded to the nearest 50 m when `from` was
  given (PostGIS, `ST_Distance` on geography). Open parcels nearest first, then the rest.
  NO coordinates in this answer. access_log: one `today_list_viewed` row (details:
  `{"count": n}`).
- `GET /api/v1/delivery/history?days=7` (1-30): my parcels with status delivered or
  problem: recipient name, house name, status, handed_to / problem_reason, time. Names
  and times only, no address, no points.
- Tests (the most important tests of B4): a parcel of the OTHER partner, a parcel from
  yesterday and a parcel of a house with no parcel for me all give 404 on EVERY delivery
  endpoint (a parametrised test that walks the router); blocked partner 403; resident
  403; distance rounding; no coordinates in captured logs or in the Today answer.

### Item 6: delivery house view + house photos
- `GET /api/v1/delivery/parcels/{parcel_id}` (open only): recipient name, house code,
  house name, address, `entrance: {lat, lon}` (5 decimals), entrance note, landmarks,
  `photos: {gate: bool, house: bool}`, `navigation_allowed` (= delivery_consent),
  `calls_allowed`, `resident_first_name`, status. GPS readings are never returned.
  access_log `entrance_viewed` (actor = partner, house and parcel links set, no details
  with points).
- `GET /api/v1/delivery/parcels/{parcel_id}/photos/{gate|house}` (open only): the bytes,
  `Cache-Control: private, no-store`. access_log `photo_viewed` `{"kind": "gate"}`.
- Ended parcel -> 410 for both. Missing photo -> 404.
- Tests: open -> 200 and one log row per view; ended -> 410; other partner -> 404;
  the answer for a house without consent has `navigation_allowed: false` but still the
  entrance.

### Item 7: navigation, call request, saved match
- `POST /api/v1/delivery/parcels/{parcel_id}/navigation` (open only): if the house has no
  delivery consent -> 403 `{"error":"no_consent"}`; else 204 and access_log
  `navigation_started` (the resident sees "Navigation started").
- `POST /api/v1/delivery/parcels/{parcel_id}/call` (open only): calls not allowed ->
  403 `{"error":"calls_not_allowed"}`; else access_log `call_requested` and
  `202 {"connected": false, "reason": "calls_not_set_up"}`. Max 3 call requests per
  parcel per 10 minutes (429 `too_many_tries` with retry_after; count from access_log).
- `POST /api/v1/delivery/parcels/{parcel_id}/label-checked` (open only): sets
  `label_checked_at` once (repeat = 204, no change). Body must be empty: any label text
  sent is refused with 422 `invalid_request` and NOT logged.
- Tests: consent rule, calls rule and the limit (fake clock), ended -> 410, a body with
  label text is refused and does not appear in logs or the DB.

### Item 8: proof photo, complete, problem
- `PUT /api/v1/delivery/parcels/{parcel_id}/proof` (open only): raw JPEG/PNG body, same
  5 MB streaming cap and cleaner as B3 (including the item 2 rotation rule); replaces an
  earlier proof photo. access_log `proof_photo_added`.
- `POST /api/v1/delivery/parcels/{parcel_id}/complete` `{handed_to}` (`resident` /
  `family_member` / `neighbour` / `left_at_gate`): no proof photo yet -> 409
  `{"error":"proof_photo_needed"}`. Else in one transaction: status `delivered`,
  `handed_to`, `completed_at = now`, `access_ends_at = now`, proof `delete_after = now +
  30 days`. access_log `parcel_delivered` `{"handed_to": "…"}`.
- `POST /api/v1/delivery/parcels/{parcel_id}/problem` `{reason}`: status `problem`,
  `problem_reason`, `access_ends_at = now`. A proof photo already uploaded is deleted.
  access_log `parcel_problem` `{"reason": "…"}`.
- Owner side: `GET /api/v1/houses/{id}/parcels/{parcel_id}/proof` (house owner only, B3
  access rule) returns the proof photo until it expires.
- `app.manage clean-photos` (B3) also deletes proof photos past `delete_after` (rows and
  files), and still reports counts only.
- Tests: complete without proof -> 409; complete ends access (detail, photos, navigation,
  call -> 410 right after); problem ends access and removes the proof photo; the
  partner cannot GET the proof after complete; owner can, a member cannot; clean-photos
  removes expired proof photos only (fake clock); reassign (item 4) after a problem
  opens access again.

### Item 9: the resident's access activity
- `GET /api/v1/houses/{id}/activity?days=30` (1-90, house owner only; members 403
  `owner_only`, strangers 404): newest first, from access_log rows of that house:
  `entrance_viewed`, `photo_viewed`, `navigation_started`, `call_requested`,
  `parcel_delivered`, `parcel_problem`, plus the owner's own house changes from B3.
  Each item: `kind`, `at`, `who` ("<partner first name> · <hub>" for partner actions,
  "You" for the owner, "Pilot team" for actor NULL), and safe details (photo kind,
  handed_to, problem reason). Never a phone number, never a point.
- Tests: the owner sees the partner's views and the delivery; a second house's events
  never appear; members 403; strangers 404; a deleted partner shows as "Delivery partner"
  (no name).

### Item 10: label + docs
- Backend build label -> `full-structure · <date> · B4`.
- `backend/README.md`: a "Delivery data (B4)" section with beginner `curl` examples
  (add-parcel, partner log-in, POST today with a fake position near 0°, 0°, open the
  parcel, proof photo, complete, then see the 410; resident activity). Fake numbers
  only.
- AGENTS.md: new "Backend B4" section (what, commits, test counts, NOT TESTED).
- docs/HANDOFF.md: state + next step (B5 admin website, or switching the app to the
  server: owner decides the order).

## Report at the end (simple English)
Commits (hash + title), test counts for both checks, the health response, a short dev
walkthrough you actually ran on the main DB (partner sees today's list without points;
other partner's parcel = 404; open house = 200 and logged; navigation refused without
consent; complete without proof = 409; complete with proof; after that 410; resident
activity shows the views), anything NOT done or NOT TESTED, and the exact commands the
owner runs to check it himself.

## Not in B4 (later)
- Real masked calls (provider + cost: owner decides), real SMS.
- B5: admin website (parcel assignment, partner approval, verify-house, problem queue).
- Live partner position on the server, routes, ETA from the server.
- Linking invited household members to accounts (owner decision, from B3).
- Label reading (ML Kit English, then Tesseract for Malayalam): after B4, in the app.
- Switching the Flutter app to the server; HTTPS, phone access, the Pi, backups.
