# Task B1: Backend foundation (FastAPI + PostgreSQL/PostGIS in Docker)

Owner approved the backend plan on 2026-11-23. This file is the full task.
Read docs/HANDOFF.md, docs/design/FLOW.md and AGENTS.md first.

## Goal
A local server on the Mac: PostgreSQL + PostGIS in Docker, a new FastAPI app
that connects to it, the first database tables, and tests. NO login, NO real
data, NO change to the Flutter app in this round. The same setup must later
run on the owner's Raspberry Pi (arm64), so everything must work on arm64.

## Rules for this round
- Branch `full-structure`. Do NOT push. One commit per item below.
- Before EVERY commit: `mobile/tool/check.sh` passes (the app is not changed,
  but the rule stays) AND `backend/tool/check.sh` passes (from item 3 on).
- No secrets in code or Git. Do NOT open, print, copy or log `backend/.env`
  (it already holds an older key). Only append to it, as described in item 2.
- Never store, log or return coordinates in API responses or logs. Phone
  numbers: last 4 digits only in any response or log.
- Python packages: ONLY the list below. Anything else: stop and ask.
- Docker images: only the official `postgres` image as a base.
- Keep the old `backend/main.py`, `backend/requirements.txt` lines and
  `backend/venv/` working and untouched (the app no longer uses them; the
  owner decides later about removing them).
- If something blocks you (Docker not running, Python too old, port in use),
  stop and tell the owner in simple English what to do. Do not work around it.

## Approved Python packages (owner approval = this exact list)
Runtime: fastapi, uvicorn[standard], sqlalchemy (2.x), psycopg[binary] (3.x),
geoalchemy2, alembic, pydantic-settings, python-dotenv, httpx.
(argon2-cffi for password hashing is added in B2, not B1.)
Dev/test: pytest, ruff.
Pin the exact installed versions with `==` in `backend/requirements-b1.txt`
(runtime) and `backend/requirements-dev.txt` (dev, includes `-r requirements-b1.txt`).
Use a NEW virtual environment `backend/.venv` (git-ignored). Python 3.11 or
newer is required: run `python3 --version` first; if older, stop and tell the
owner to install Python 3.12 (Homebrew `brew install python@3.12`).

## Items (one commit each)

### Item 1: this task file + HANDOFF fix
- Commit this file.
- Check docs/HANDOFF.md says correctly which commits are pushed (r6 and r7
  were local when this was written). Fix it if it is out of date.

### Item 2: database in Docker
- `backend/docker/postgis/Dockerfile`: `FROM postgres:17-bookworm`, then
  `apt-get install -y --no-install-recommends postgresql-17-postgis-3`
  (clean apt lists). Reason: the official `postgis/postgis` image is amd64
  only; this builds natively on the M1 Mac and on the Pi (arm64).
- `backend/compose.yaml` with one service `db`:
  - builds the Dockerfile above, image name `geopost-postgis:17`
  - container name `geopost-db`, `restart: unless-stopped`
  - port `127.0.0.1:5433:5432` ONLY (never 0.0.0.0; 5433 avoids clashes)
  - named volume `geopost_pgdata` for data
  - env from `backend/.env`: POSTGRES_DB, POSTGRES_USER, POSTGRES_PASSWORD
  - healthcheck with `pg_isready`
  - an init SQL file (`backend/docker/postgis/init/01_extensions.sql`) that
    creates extensions `postgis` and `pgcrypto` and a second database
    `geopost_test` (with the same extensions) for tests.
- `backend/.env.example` (committed, placeholder values only):
  APP_ENV=dev, POSTGRES_DB=geopost, POSTGRES_USER=geopost,
  POSTGRES_PASSWORD=change-me, DATABASE_URL and TEST_DATABASE_URL using
  `postgresql+psycopg://...@127.0.0.1:5433/...`.
- Add the real values to `backend/.env` WITHOUT reading it: first check with
  `grep -c '^POSTGRES_PASSWORD=' backend/.env` (prints only a number). If 0,
  append the lines with a freshly generated random password
  (`python3 -c "import secrets;print(secrets.token_urlsafe(24))"` piped
  straight into the file, never echoed to the terminal). If not 0, stop and ask.
- Check `git check-ignore backend/.env` still matches, then
  `docker compose -f backend/compose.yaml up -d --build` and wait for healthy.
  Report the output of `docker compose ps` and
  `SELECT postgis_full_version();` (version only).

### Item 3: FastAPI app skeleton + health
- New package `backend/app/`: `main.py` (create_app), `config.py`
  (pydantic-settings, reads `backend/.env`), `db.py` (SQLAlchemy 2 engine +
  session), `api/health.py`.
- `GET /api/v1/health` returns only: status, database ok/error, PostGIS
  version, build label `full-structure · <date> · B1`. No URLs, user names,
  passwords or hosts in the response or logs.
- Run with `uvicorn app.main:app --reload --host 127.0.0.1 --port 8000` from
  `backend/` (127.0.0.1 only for now; phone access comes in a later round).
- `backend/tool/check.sh`: `ruff check app tests` + `pytest -q`; fails on any
  error.
- Tests (`backend/tests/`): health returns ok when the DB is up; the response
  has no password/host; settings fail clearly if DATABASE_URL is missing.

### Item 4: tables (Alembic migration 0001)
Alembic set up in `backend/alembic/`, reading the URL from settings (never a
hard-coded URL in alembic.ini). UUID primary keys (`gen_random_uuid()`),
`created_at`/`updated_at` timestamptz. Use Postgres enums or CHECKs.
- `users`: password_hash (text, nullable until the user sets a password;
  r8: password + OTP option; hashing with Argon2 comes in B2),
  phone_e164 (unique, server-side only, needed for OTP in B2),
  display_name, role (resident / delivery_partner / admin),
  status (active / blocked).
- `houses`: house_code (unique, format GP-XXX-XXX-XXX), qr_token (unique,
  opaque random, no meaning), owner_user_id -> users, house_name (required),
  road, area, pin_code (6 digits, CHECK), entrance_point
  `geography(Point,4326)` NOT NULL (the resident-confirmed entrance only; no
  GPS readings, no Google data), entrance_note, landmarks (text[]),
  verification_status (pending / verified / needs_retake, default pending),
  delivery_consent (bool, default false), delivery_consent_changed_at.
  calls_allowed (bool, default false), calls_allowed_changed_at (r7: a
  separate consent; calls are masked later, the partner never gets the number).
  has_gate_photo is NOT a column yet (photo storage comes in B3).
  GiST index on entrance_point.
- `household_members`: house_id -> houses, user_id -> users (nullable),
  name, relationship (owner / spouse / parent / child / tenant / other),
  access_level, phone_last4 (nullable, CHECK exactly 4 digits). No full
  phone number in this table.
- `delivery_partners`: user_id -> users (unique), hub_name, status
  (approved / blocked), approved_by -> users (admin), approved_at.
  Partners exist only when the pilot team adds them (no self sign-up).
- `parcels`: house_id -> houses, assigned_partner_id -> delivery_partners,
  delivery_date (date), recipient_name, status (assigned / delivered /
  problem), handed_to (resident / family_member / neighbour / left_at_gate,
  nullable), completed_at, access_ends_at. Index on
  (assigned_partner_id, delivery_date).
- `access_log`: bigint identity id, at (timestamptz default now()),
  actor_user_id, actor_role, action (text, e.g. view_entrance,
  navigation_started, call_requested, label_match_saved, delivery_completed,
  admin_approve), house_id,
  parcel_id (nullable), details jsonb. APPEND-ONLY: a trigger that raises an
  error on UPDATE or DELETE. Never coordinates or full phone numbers in
  details (add a CHECK or a test that rejects keys like lat, lon, lng,
  latitude, longitude, phone).
- Tests: migration upgrade and downgrade on `geopost_test`; unique
  house_code / qr_token / phone; pin_code and phone_last4 checks; one
  delivery_partners row per user; access_log UPDATE and DELETE both fail.

### Item 5: dev seed (fake data only)
- `python -m app.seed` refuses to run unless APP_ENV=dev. Inserts the same
  FAKE demo data the app uses (Rose Cottage etc., demo names, fictional
  points, 1 admin, 2 partners, 1 resident, today's parcels). No real people,
  real phone numbers or real house locations. Safe to run twice.
- Test: seed refuses when APP_ENV is not dev; running twice gives no duplicates.

### Item 6: docs
- `backend/README.md`: beginner steps (start Docker, `docker compose up -d`,
  create venv, install, `alembic upgrade head`, seed, run, open
  http://127.0.0.1:8000/api/v1/health, stop everything, where data lives,
  how to wipe the dev database).
- Update AGENTS.md (new "B1" section: what was built, test counts, NOT
  TESTED items) and docs/HANDOFF.md (state + next step B2).
- Do not change the app build label (the app did not change); the backend
  label is in /health.

## Report at the end (simple English)
Commits (hash + title), test counts for both checks, the `docker compose ps`
output, the health response, anything NOT done or NOT TESTED, and the exact
commands the owner should run to check it himself.

## Not in B1 (later rounds)
B2 login (phone + OTP in server log, roles, approved partner list), B3
resident data, B4 delivery data (assigned only, access ends on complete,
every view logged), B5 admin website, phone access to the server, the Pi move,
backups, encryption of phone numbers at rest.
