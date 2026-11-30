# GEOPOST AI backend (B1-B4: local server on the Mac, with login, house data and delivery data)

A FastAPI app and a PostgreSQL 17 + PostGIS database in Docker. Everything
runs on this computer only (127.0.0.1). The Flutter app does not use it yet.
Works on arm64 (M1 Mac now, Raspberry Pi later).

All commands below are run from the project folder `GEOPOST-AI/` unless a
step says `cd backend`.

## What you need
- Docker Desktop, running (whale icon in the menu bar).
- Python 3.11 or newer: `python3 --version`.

## 1. Settings file (once)
`backend/.env` holds the real settings and is never committed.
If it does not have the database lines yet, copy them from
`backend/.env.example` and replace `change-me` with a long random password
(the same password in POSTGRES_PASSWORD, DATABASE_URL and TEST_DATABASE_URL).
Never paste `backend/.env` into a chat, an email or a screenshot.

## 2. Start the database
```sh
docker compose -f backend/compose.yaml up -d --build
docker compose -f backend/compose.yaml ps        # wait for "(healthy)"
```
The first start builds the image (a few minutes) and creates two databases:
`geopost` (dev data) and `geopost_test` (used only by the tests).
The database listens on 127.0.0.1:5433 only, never on the network.

## 3. Python environment (once)
```sh
cd backend
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements-dev.txt
```
`requirements-b1.txt` is what the server needs; `requirements-dev.txt` adds
pytest and ruff for the checks.

## 4. Create the tables
```sh
cd backend
.venv/bin/alembic upgrade head
.venv/bin/alembic current          # shows: 0002 (head)
```

## 5. Fake demo data (optional)
```sh
cd backend
.venv/bin/python -m app.seed
```
Only fake data: demo names, +999 phone numbers (a code no real phone has),
points in the sea near 0°, 0°. It refuses unless `APP_ENV=dev` and the
database is on this computer. Safe to run again: it adds nothing twice
(on a new day it adds that day's parcels).

## 6. Run the server
```sh
cd backend
.venv/bin/uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```
Open http://127.0.0.1:8000/api/v1/health. You should see:
```json
{"status":"ok","database":"ok","postgis_version":"3.7.0","build":"full-structure · 2026-11-30 · B4"}
```
If the database is stopped it answers `"database":"error"` (HTTP 503).
Stop the server with Ctrl+C.

## Phone access on home Wi-Fi (dev)
Use this only on your own, trusted home Wi-Fi. HTTPS, the Pi and Cloudflare Tunnel
come later.
1. Put the Mac and the phone on the same Wi-Fi.
2. Start the server for the phone (instead of step 6):
   ```sh
   backend/tool/run_lan.sh
   ```
   It finds the Mac's Wi-Fi address (for example 192.168.1.12), refuses to start if
   there is none or if it is not a private home address (192.168.x.x, 10.x.x.x,
   172.16-31.x.x), and prints the line for the app:
   `--dart-define=API_BASE_URL=http://192.168.1.12:8000`.
   It always runs with `APP_ENV=dev`. The database stays on 127.0.0.1.
3. If macOS asks "Do you want the application Python to accept incoming network
   connections?", click Allow.
4. On the phone's browser open `http://<mac-ip>:8000/api/v1/health`: it shows the same
   answer as above.
5. Sign-in codes appear in this server window as `DEV OTP for ****NNNN (...)`.

Safety: the server refuses to start on a Wi-Fi address unless `APP_ENV=dev`, and never
starts on 0.0.0.0 or a public address (it reads the `--host` value, or the address
`run_lan.sh` passes in `GEOPOST_BIND_HOST`). While it listens on the Wi-Fi address it
does not answer on 127.0.0.1. The per-address limit for code requests counts each
phone's own Wi-Fi address.

## Log in (B2)
The server can create accounts and log people in. There is NO real SMS yet:
in dev (`APP_ENV=dev`) the one-time code is written in the server window.
Use fake numbers like `+99900000099` (the `+999` range works only in dev).
Never type a real person's number into these examples.

Keep the server running in one Terminal window (step 6) and use a second one:
```sh
B=http://127.0.0.1:8000/api/v1
J='Content-Type: application/json'

# 1. Ask for a sign-up code. The answer is always the same:
curl -s -H "$J" -d '{"phone":"+99900000099","purpose":"signup"}' $B/auth/otp/request
#    {"sent":true,"retry_after":60}
#    In the SERVER window you see:  DEV OTP for ****0099 (signup): 123456

# 2. Send the code back. You get a ticket (valid 10 minutes, once):
curl -s -H "$J" -d '{"phone":"+99900000099","purpose":"signup","code":"123456"}' $B/auth/otp/verify
#    {"ticket":"..."}

# 3. Create the account (name + password: 8+ characters, a letter, a number):
curl -s -H "$J" -d '{"ticket":"PASTE-TICKET","name":"Demo Person","password":"rose2cottage"}' $B/auth/signup
#    {"token":"...","role":"resident","expires_at":"..."}

# 4. Who am I? (only the last 4 digits of the number)
curl -s -H "Authorization: Bearer PASTE-TOKEN" $B/me

# 5. Log out (answer: nothing, HTTP 204), then log in again with the password:
curl -s -X POST -H "Authorization: Bearer PASTE-TOKEN" $B/auth/logout
curl -s -H "$J" -d '{"phone":"+99900000099","password":"rose2cottage"}' $B/auth/login
```
Other calls: `POST /auth/password/reset`, `/auth/partner/setup`,
`/auth/password/change`, `DELETE /me` (delete the account, needs the password).
A failed log-in always says `{"error":"wrong_mobile_or_password"}`; after 5
failures in 15 minutes the number is locked for 15 minutes. Too many code
requests: `{"error":"too_many_tries","retry_after":...}`.
Outside dev there is no SMS sender yet: code requests answer `sms_not_set_up`.

### Delivery partners and admins (server console)
Partners cannot sign up themselves. Until the admin website (B5), add them here:
```sh
cd backend
.venv/bin/python -m app.manage add-partner --phone +99900000098 --name "Demo Partner" --hub "Demo Hub"
.venv/bin/python -m app.manage block-partner --phone +99900000098     # also ends their sessions
.venv/bin/python -m app.manage unblock-partner --phone +99900000098
.venv/bin/python -m app.manage add-admin --phone +99900000097 --name "Demo Admin"
```
A new partner sets a password in the app with "First time? Set your password";
a new admin uses "Forgot password". The output shows the last 4 digits only.

### Reviewer test number (for the Play / App Store reviewers)
Off by default. Before store review, add these three lines to `backend/.env`
yourself (a real number you control, a 6-digit code you choose), then restart:
```
REVIEW_LOGIN_ENABLED=true
REVIEW_PHONE=+91XXXXXXXXXX
REVIEW_OTP=XXXXXX
```
Then "Log in with OTP" for that number sends nothing and accepts REVIEW_OTP
(once per request, still rate-limited). The review account is always a resident
and every sign-in is written to `access_log` as `review_signed_in`. The server
refuses to start if a value is missing, the code is not 6 digits, or the number
belongs to a delivery partner or admin. Switch it off after the review
(`REVIEW_LOGIN_ENABLED=false`).

## House data (B3)
A signed-in resident can register a house, read and edit it, manage the
household, set the two choices (delivery-partner access, calls) and store a
gate photo and a house photo. One resident can NEVER see another resident's
house: it always answers `{"error":"not_found"}` (HTTP 404), as if it did not
exist. Delivery partners and admins get `{"error":"wrong_role"}` here (their
house access comes with B4 / B5). The app is not switched to the server yet.

Who sees what:

| | Owner | Member `id_and_entrance` | Member `id_only` |
|---|---|---|---|
| House ID, name, address | yes | yes | yes |
| Entrance pin, note, landmarks, photos | yes | yes | no |
| Choices, QR token, entrance source | yes | no | no |
| Change anything | yes | no (`owner_only`) | no (`owner_only`) |

A member sees a house only when their household row is linked to their
account (linking an invited number to an account comes later). GPS readings
are stored but never returned (they are for the pilot team's checks).

Use fake values only: numbers like `+99900000099` and points in the sea near
0°, 0° (never a real house). Log in first (section "Log in (B2)") and keep the token:
```sh
B=http://127.0.0.1:8000/api/v1
J='Content-Type: application/json'
T=PASTE-TOKEN
A="Authorization: Bearer $T"

# 1. Register a house (answer 201: the owner view with id, house_code, qr_token).
#    inside_reading / entrance_reading are optional GPS readings (all four
#    values or none); entrance is the pin the resident placed.
curl -s -H "$J" -H "$A" -d '{"house_name":"Demo Villa","road":"Demo Road","area":"Demo Area",
  "pin_code":"676121","entrance":{"lat":-0.00321,"lon":0.00654},
  "inside_reading":{"lat":-0.00325,"lon":0.00650,"accuracy_m":9,"captured_at":"2026-11-29T18:00:00Z"},
  "entrance_note":"Fake note.","landmarks":["Blue gate"],
  "delivery_consent":true,"calls_allowed":false}' $B/houses
H=PASTE-HOUSE-ID

# 2. Read it (and the list of my houses: no points in the list).
curl -s -H "$A" $B/houses/$H
curl -s -H "$A" $B/houses

# 3. Edit details or move the pin (any change -> "pending"; House ID and QR stay).
curl -s -X PATCH -H "$J" -H "$A" -d '{"entrance_note":"Green gate."}' $B/houses/$H

# 4. Landmarks (replaces the list) and the two choices.
curl -s -X PUT -H "$J" -H "$A" -d '{"landmarks":["Blue gate","Tea shop"]}' $B/houses/$H/landmarks
curl -s -X PUT -H "$J" -H "$A" -d '{"calls_allowed":true}' $B/houses/$H/choices

# 5. Add a household member. The mobile is optional; only its last 4 digits are kept.
curl -s -H "$J" -H "$A" -d '{"name":"Demo Spouse","relationship":"spouse",
  "access":"id_and_entrance","mobile":"+99900000095"}' $B/houses/$H/members
curl -s -H "$A" $B/houses/$H/members

# 6. Upload a gate photo (the raw file, JPEG or PNG, at most 5 MB). The server
#    removes EXIF / GPS / text data again. Read it back with GET.
curl -s -X PUT -H "$A" -H "Content-Type: image/jpeg" --data-binary @gate.jpg $B/houses/$H/photos/gate
curl -s -H "$A" -o gate_back.jpg $B/houses/$H/photos/gate

# 7. Delete the house (needs your password; members, photos and parcels go too).
curl -s -X DELETE -H "$J" -H "$A" -d '{"password":"rose2cottage"}' $B/houses/$H
```
Other calls: `PATCH` / `DELETE /houses/{id}/members/{member_id}`,
`DELETE /houses/{id}/photos/gate` (or `house`). Errors are short codes, for
example `{"error":"invalid_request","fields":["pin_code"]}` (the value you
sent is never repeated), `too_many_houses` (max 5), `too_many_members` (max 10
with the owner), `invalid_access` (`full` cannot be given), `owner_row`,
`unsupported_photo` (HTTP 415), `photo_too_large` (HTTP 413).

### Verification and photo clean-up (server console)
Until the admin website (B5), the pilot team sets a house's status here:
```sh
cd backend
.venv/bin/python -m app.manage verify-house --code GP-XXX-XXX-XXX --status verified   # or needs_retake, pending
.venv/bin/python -m app.manage clean-photos --dry-run   # only counts
.venv/bin/python -m app.manage clean-photos             # removes photo files without a row, and rows without a file
```
Photos are stored in `backend/storage/photos/` (git-ignored, never committed),
named by random IDs only. Another folder can be set with `PHOTO_DIR` (not
needed). `backend/storage/` is not backed up yet: that comes with the Pi move.

## Delivery data (B4)
An approved delivery partner sees ONLY the parcels assigned to them for today
(the date in India, Asia/Kolkata). For an open parcel they can open the
delivery house (entrance, note, landmarks, gate and house photos), start
navigation (only if the resident gave delivery consent), ask for a call (only
if the resident allows calls; there is no calling provider yet, so it answers
`{"connected":false,"reason":"calls_not_set_up"}`), upload the proof photo and
complete the parcel, or report a problem. Completing or reporting a problem
ENDS the partner's access: after that every call for that parcel answers
`{"error":"access_ended"}` (HTTP 410). A parcel that is not theirs today
answers `{"error":"not_found"}` (HTTP 404). Every look at an entrance or a
photo is written to `access_log`, and the house owner can read it.

Until the admin website (B5), the hub gives out parcels here (date = today in
India unless `--date` is given; numbers show as the last 4 digits only):
```sh
cd backend
.venv/bin/python -m app.manage add-parcel --house GP-7K4-92M-Q31 --partner-phone +99900000011 --recipient "Demo Person"
.venv/bin/python -m app.manage list-parcels                 # or --date 2026-11-30
.venv/bin/python -m app.manage reassign-parcel --parcel PASTE-PARCEL-ID --partner-phone +99900000012
```
`reassign-parcel` works only for an open parcel or one with a problem; it opens
it again (and removes an old proof photo).

The seed partners (`+99900000011`, `+99900000012`) have no password: log in with
a code. The code appears in the SERVER window (`DEV OTP for ****0011 (login)`):
```sh
B=http://127.0.0.1:8000/api/v1
J='Content-Type: application/json'
curl -s -H "$J" -d '{"phone":"+99900000011","purpose":"login"}' $B/auth/otp/request
curl -s -H "$J" -d '{"phone":"+99900000011","purpose":"login","code":"PASTE-CODE"}' $B/auth/otp/verify
P="Authorization: Bearer PASTE-TOKEN"

# 1. Today's list. "from" is my position (fake, near 0°, 0°); it is sent in the
#    body (never in a URL), used for the distance only and never stored. The
#    answer has no coordinates: open parcels come first, nearest first, with
#    distance_m rounded to 50 m; done ones follow.
curl -s -H "$J" -H "$P" -d '{"from":{"lat":-0.0025,"lon":0.0035}}' $B/delivery/today
X=PASTE-PARCEL-ID

# 2. Open the delivery house (logged as entrance_viewed) and its photos.
curl -s -H "$P" $B/delivery/parcels/$X
curl -s -H "$P" -o gate_seen.jpg $B/delivery/parcels/$X/photos/gate

# 3. Start navigation (204, or {"error":"no_consent"}), ask for a call (202),
#    mark the label as checked (only the time is kept; send NO text).
curl -s -X POST -H "$P" $B/delivery/parcels/$X/navigation
curl -s -X POST -H "$P" $B/delivery/parcels/$X/call
curl -s -X POST -H "$P" $B/delivery/parcels/$X/label-checked

# 4. Proof photo (raw JPEG or PNG, max 5 MB; metadata removed on the server,
#    a JPEG keeps only its "which way up" value), then complete.
#    Without a proof photo: {"error":"proof_photo_needed"} (HTTP 409).
curl -s -X PUT -H "$P" -H "Content-Type: image/jpeg" --data-binary @proof.jpg $B/delivery/parcels/$X/proof
curl -s -H "$J" -H "$P" -d '{"handed_to":"family_member"}' $B/delivery/parcels/$X/complete
#    handed_to: resident, family_member, neighbour or left_at_gate.
#    Or report a problem instead (no free text):
#    -d '{"reason":"gate_locked"}' .../problem   (wrong_pin, nobody_answered,
#    gate_locked, address_mismatch, other)

# 5. Now access has ended:
curl -s -H "$P" $B/delivery/parcels/$X          # {"error":"access_ended"}
curl -s -H "$P" "$B/delivery/history?days=7"    # names and times only
```
The resident (house owner) sees who used their house data, newest first, and
the proof photo of a delivery (kept 30 days). Log in as the resident (for the
seed: `+99900000021` owns Rose Cottage; log in with a code as above):
```sh
R="Authorization: Bearer PASTE-RESIDENT-TOKEN"
curl -s -H "$R" "$B/houses/PASTE-HOUSE-ID/activity?days=30"
#  [{"kind":"entrance_viewed","at":"...","who":"Demo · Mongam Demo Hub","details":{},"parcel_id":"..."}, ...]
curl -s -H "$R" -o proof_seen.jpg $B/houses/PASTE-HOUSE-ID/parcels/PASTE-PARCEL-ID/proof
```
"who" is the partner's first name and hub (never a phone number), "You" for the
owner's own changes, and "Pilot team" for the server console. Members get
`owner_only`. `clean-photos` (see House data) also removes proof photos 30 days
after the delivery.

## 7. Checks (before every commit)
```sh
backend/tool/check.sh     # ruff + pytest; needs the database running
mobile/tool/check.sh      # the app's checks
```
The tests use `geopost_test` only and refuse to run against anything else.

## Stop everything
```sh
docker compose -f backend/compose.yaml stop      # stop, keep the data
docker compose -f backend/compose.yaml start     # start again later
```
The container restarts by itself when Docker Desktop starts, until you stop it.

## Where the data lives
In the Docker volume `geopost_pgdata` (inside Docker Desktop), not in this
folder and not in Git. `docker volume ls` shows it. Resident photos (B3) are
files in `backend/storage/photos/` (git-ignored), and so are delivery proof photos (B4).

## Wipe the dev database (start from empty)
This deletes ALL data in both databases (`geopost` and `geopost_test`):
```sh
docker compose -f backend/compose.yaml down -v   # -v removes the geopost_pgdata volume
docker compose -f backend/compose.yaml up -d --build
cd backend && .venv/bin/alembic upgrade head && .venv/bin/python -m app.seed
.venv/bin/python -m app.manage clean-photos   # the old photo files have no rows any more
```

## Rules
- No coordinates or full phone numbers in logs, URLs or error text, and no full
  phone numbers in answers (last 4 digits only). The entrance pin is returned
  only in JSON to the owner and `id_and_entrance` members. `access_log` is
  append-only and rejects coordinate/phone keys.
- Photos: metadata removed on the server too (a JPEG keeps only its Orientation
  value); files named by random IDs only.
- Delivery partners: only today's assigned parcels; access ends on complete or
  problem; every entrance or photo view is in `access_log`; the partner's
  position is never stored.
- `/api/v1/health` never shows URLs, hosts, user names or passwords.
- Only the approved Python packages (see `docs/tasks/B1_BACKEND_FOUNDATION.md`).
- The old `backend/main.py`, `backend/requirements.txt` and `backend/venv/`
  are kept untouched (not used; the owner decides later).
