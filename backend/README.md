# GEOPOST AI backend (B1: local server on the Mac)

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
.venv/bin/alembic current          # shows: 0001 (head)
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
{"status":"ok","database":"ok","postgis_version":"3.7.0","build":"full-structure · 2026-11-27 · B1"}
```
If the database is stopped it answers `"database":"error"` (HTTP 503).
Stop the server with Ctrl+C.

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
