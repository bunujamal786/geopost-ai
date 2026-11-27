# GEOPOST AI backend (B1 + B2: local server on the Mac, with login)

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
{"status":"ok","database":"ok","postgis_version":"3.7.0","build":"full-structure · 2026-11-27 · B2"}
```
If the database is stopped it answers `"database":"error"` (HTTP 503).
Stop the server with Ctrl+C.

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
folder and not in Git. `docker volume ls` shows it.

## Wipe the dev database (start from empty)
This deletes ALL data in both databases (`geopost` and `geopost_test`):
```sh
docker compose -f backend/compose.yaml down -v   # -v removes the geopost_pgdata volume
docker compose -f backend/compose.yaml up -d --build
cd backend && .venv/bin/alembic upgrade head && .venv/bin/python -m app.seed
```

## Rules
- No coordinates or full phone numbers in API responses or logs (last 4
  digits only). `access_log` is append-only and rejects coordinate/phone keys.
- `/api/v1/health` never shows URLs, hosts, user names or passwords.
- Only the approved Python packages (see `docs/tasks/B1_BACKEND_FOUNDATION.md`).
- The old `backend/main.py`, `backend/requirements.txt` and `backend/venv/`
  are kept untouched (not used; the owner decides later).
