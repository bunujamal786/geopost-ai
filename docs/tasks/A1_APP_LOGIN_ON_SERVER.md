# Task A1: the app talks to the server, part 1 (phone access + real sign-in)

Written in chat on 2026-11-30. The owner asked which next step matters more and chose
"switch the app to the server" over B5 (admin website). Switching is split in three
rounds so each one fits the usage limit and can be tested on the S23:
- **A1 (this file):** the phone reaches the Mac's server on home Wi-Fi, and sign-up,
  log-in, OTP, forgot/change password, partner first-time set-up and log-out use the
  real server (B2). House, household and delivery screens stay on demo data.
- A2: resident house data (register, Home, owner edits, household, photos, choices,
  activity) on the server (B3, B4 item 9).
- A3: delivery partner screens on the server (B4).
Read docs/HANDOFF.md, docs/design/FLOW.md (sign-in part), AGENTS.md (r8, "Backend B2")
and backend/README.md "Log in (B2)" first.

## Rules for this round
- Branch `full-structure`. Do NOT push. One commit per item. Add files BY NAME only.
- Before EVERY commit: `mobile/tool/check.sh` AND `backend/tool/check.sh` pass.
- Backups before editing an existing file (`backups/a1-<item>-<time>/`, outside Git).
- NO new packages (app or backend). The app already has `http` (use `package:http` and
  its `http/testing.dart` MockClient for tests). If something truly needs a package,
  stop and ask.
- Never open, print, copy or log `backend/.env`. No new `.env` line.
- Passwords, OTP codes, tokens and tickets: never in logs, routes, shared_preferences,
  files, error text or test output; in the app they live in memory only.
- Phone numbers: never logged; shown as last 4 digits only, as today.
- **Demo mode stays the default.** With no `API_BASE_URL` given at build time the app
  behaves exactly as r9 (all 511 tests keep passing unchanged). Server mode is switched
  on only by `--dart-define=API_BASE_URL=http://<mac-ip>:8000`.
- Do not change the r8 screens' texts, flow or rules, the map rules or the drag pin.
- If something blocks you, stop and tell the owner in simple English.
- Claude usage limit: it is always safe to stop between items; if you stop mid-item, say
  which files are unfinished.

## Owner decisions this file uses (defaults; the owner can change them later)
- Phone access for development = home Wi-Fi only. The server listens on the Mac's Wi-Fi
  address (not 0.0.0.0), only with `APP_ENV=dev`, only on a private address
  (192.168.x.x, 10.x.x.x, 172.16-31.x.x). The database stays on 127.0.0.1. HTTPS, the Pi
  and Cloudflare Tunnel come later. Use only on a trusted home network.
- Session token: kept **in memory only** (no secure-storage package). After the app is
  closed, a resident or partner logs in again. The delivery-partner mode flag stays as
  today (one on/off flag, no personal data). Keeping people signed in safely needs
  `flutter_secure_storage`: owner decision later.
- Android cleartext (http://): allowed only in debug and profile builds (needed for
  `http://<mac-ip>:8000`). Release builds: HTTPS only. The owner tests server mode with
  `flutter run --profile`.
- In dev the OTP is read from the server window on the Mac (B2 `DEV OTP for ****NNNN`).
- Server error codes map to the app's existing texts; a network failure or timeout
  (10 s) shows one short message: "Can't reach the server. Check your connection and try
  again." No raw server text is ever shown.

## Items (one commit each)

### Item 1: this task file + docs
- Commit this file as `docs/tasks/A1_APP_LOGIN_ON_SERVER.md`.
- docs/HANDOFF.md "Next steps": owner chose app-on-server before B5 (2026-11-30); A1
  started; A2 and A3 planned. If AGENTS.md / HANDOFF.md have uncommitted owner edits,
  keep them exactly and commit them here; say so in the commit message.

### Item 2: backend dev server on home Wi-Fi
- `backend/tool/run_lan.sh`: finds the Mac's Wi-Fi address (`ipconfig getifaddr en0`,
  then `en1`), refuses if none or if it is not a private address, then runs
  `.venv/bin/uvicorn app.main:app --host <that address> --port 8000` and prints, in
  simple English, the exact `--dart-define=API_BASE_URL=http://<address>:8000` line for
  the app. It never prints secrets.
- `app/config.py` / start-up: if the server is started on a non-loopback address while
  `APP_ENV` is not `dev`, refuse to start with a clear message. (Read the host from the
  uvicorn command line or an env var set by `run_lan.sh`; choose the simplest safe way
  and explain it.)
- The rate limit per client IP (B2) keeps working with phone requests (the phone's LAN
  address).
- Tests: the private-address check (yes: 192.168.1.5, 10.0.0.2, 172.20.1.1; no:
  8.8.8.8, 172.32.0.1, 0.0.0.0, empty); the start-up guard.
- backend/README.md: "Phone access on home Wi-Fi (dev)" section: same Wi-Fi, run
  `backend/tool/run_lan.sh`, allow the macOS firewall prompt, test
  `http://<mac-ip>:8000/api/v1/health` in the phone's browser.

### Item 3: app API client
- `mobile/lib/api/api_config.dart`: `ApiConfig.baseUrl` from
  `String.fromEnvironment('API_BASE_URL')`; empty = demo mode. Refuse (assert + demo
  fallback) a URL with a path, query or credentials in it.
- `mobile/lib/api/api_client.dart`: one small client over `package:http`: JSON in/out
  (UTF-8), 10 s timeout, `Authorization: Bearer <token>` from an in-memory holder,
  maps answers to typed results / an `ApiException(code, status, retryAfter)`; network
  errors and timeouts -> `ApiException('network')`. It never logs URLs with data,
  bodies, tokens or phone numbers. A 401 `not_signed_in` clears the token.
- Tests (MockClient): success, each error shape (B2's `{"error":…}`, 422
  `invalid_request`, 429 with `retry_after`), timeout, no network, token header sent,
  401 clears the token, nothing secret in captured `debugPrint` output.

### Item 4: ServerAuthRepository
- `mobile/lib/data/server_auth_repository.dart` implements the existing
  `AuthRepository` against B2: `POST /auth/otp/request`, `/otp/verify`, `/signup`,
  `/login`, `/password/reset`, `/partner/setup`, `/password/change`, `/logout`,
  `GET /me`. Mobile numbers: the app's 10 digits -> `+91…` in the JSON body only.
  OTP tickets stay in memory and are dropped after use or on leaving the flow.
- Error mapping to the app's existing texts (AuthCopy / screen texts):
  `wrong_mobile_or_password`, `wrong_or_expired_code`, `too_many_tries` (with the wait
  time), `weak_password`, `account_exists`, `wrong_current_password`,
  `invalid_mobile`, `sms_not_set_up`, `network`. If a needed text does not exist, add
  ONE short text and list it in the report.
- Role check: after log-in, a `delivery_partner` token in resident mode (or a resident in
  partner mode) is signed out again and shown the normal failed log-in text (never says
  which part was wrong).
- Tests (MockClient): every method's happy path and each error; the ticket is never sent
  twice; the password is never in an exception message; `isDemo` is false.

### Item 5: wire server mode into the app
- When `ApiConfig.baseUrl` is set, `GeoPostApp` / `createRouter` uses
  `ServerAuthRepository`; every other repository stays demo (A2/A3 switch them).
- The build label shows ` · server` at the end in server mode (e.g.
  `full-structure · <date> · A1 · server`), so the S23 tester can see which mode runs.
- Settings: in server mode only, a small grey line under the build label: "Sign-in uses
  the test server. House and delivery data are still demo." (removed again in A3).
- Tests: demo mode unchanged (the existing 511 tests); server mode picks
  ServerAuthRepository; the label and the Settings line appear only in server mode.

### Item 6: Android cleartext only in debug and profile
- Move `android:usesCleartextTraffic="true"` out of `src/main/AndroidManifest.xml`
  (release: false/absent) into `src/debug` and `src/profile` manifests (merge with
  `tools:replace` if needed). Check first that nothing in release uses `http://` (OSM,
  Photon, Nominatim, Esri are https); report what you checked.
- Build check: `flutter build apk --release` and `flutter build apk --profile` both
  succeed (report; no device needed).

### Item 7: label + docs
- App build label -> `full-structure · <date> · A1` (` · server` added in server mode).
- docs/HANDOFF.md: "S23 checks for A1" (below) and state. AGENTS.md: "Round A1" section
  (what, commits, test counts, NOT TESTED). FLOW.md: one line that sign-in uses the
  server when `API_BASE_URL` is set.
- S23 checks for A1 (copy into HANDOFF):
  1. Mac and S23 on the same home Wi-Fi; `backend/tool/run_lan.sh` running; the phone's
     browser opens `http://<mac-ip>:8000/api/v1/health` and shows the B4 build.
  2. `flutter run --profile -d <S23-ID> --dart-define=API_BASE_URL=http://<mac-ip>:8000`;
     label ends with `· server`.
  3. Create account with your own number: the code appears in the Mac's server window as
     `DEV OTP for ****NNNN`; enter it, set name + password; you reach Consent.
  4. Close the app fully, open it again (`flutter run` again if needed), Log in with the
     password: works. Wrong password: the normal error text. 5 wrong tries: "too many
     tries" with a wait time.
  5. Forgot password with OTP, then log in with the new password. Change password in
     Settings. Log out.
  6. Partner: on the Mac run `.venv/bin/python -m app.manage add-partner --phone
     +91<another number of yours> --name "Test" --hub "Mongam Demo Hub"`; in the app use
     "Delivery partner? Sign in here" -> "First time? Set your password" -> code from the
     server window -> set password -> Today (demo data).
  7. Turn the Mac's Wi-Fi off (or stop the server): log-in shows "Can't reach the
     server…" and the app does not freeze.
  8. Demo build (no `--dart-define`) still works exactly as r9.

## Report at the end (simple English)
Commits, test counts for both checks, the exact commands the owner runs (server and
app), what the owner should test on the S23 (the list above), the texts added, and
anything NOT done or NOT TESTED.

## Not in A1 (later)
- A2: resident house data on the server; A3: delivery on the server (then the Settings
  demo line goes away).
- Staying signed in after closing the app (needs `flutter_secure_storage`: owner
  decision), real SMS, HTTPS, the Pi + Cloudflare Tunnel, account deletion screen in the
  app (S1), B5 admin website.
