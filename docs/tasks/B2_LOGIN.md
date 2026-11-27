# Task B2: Login on the server (password + OTP, roles, approved partners, rate limits, account deletion)

Written in chat on 2026-11-27 after the owner said "start B2". This file is the full task.
Read docs/HANDOFF.md, docs/design/FLOW.md (sign-in part), AGENTS.md ("Backend B1") and
docs/tasks/B1_BACKEND_FOUNDATION.md first. B1 is pushed (`5a3e90b`); `c6ad893` (S1 task
file) is local.

## Goal
The server can create accounts, log people in and out, and know who is calling it and
with which role. Same rules as the app's r8 screens (FLOW.md). NO change to the Flutter
app in this round (the app is switched to the server later). NO real SMS: in dev the OTP
is written to the server log. Still 127.0.0.1 only.

## Rules for this round (same as B1, plus the new ones)
- Branch `full-structure`. Do NOT push. One commit per item. Add files BY NAME only.
- Before EVERY commit: `mobile/tool/check.sh` AND `backend/tool/check.sh` pass.
- Backups before editing an existing file (copy to `*.bak-b2` outside Git, or rely on the
  clean Git tree and say so in the report).
- Never open, print, copy or log `backend/.env`. Only append to it, the B1 way
  (`grep -c '^NAME=' backend/.env` first; if 0, append; if not 0, stop and ask).
- Passwords, OTP codes, tokens and tickets: never in logs, URLs, query strings, error
  text, `access_log` or test output. Only hashes are stored.
  ONE exception: in `APP_ENV=dev` the dev OTP sender logs the code (see item 4).
- Phone numbers: last 4 digits only in any response or log. Phone numbers travel only in
  POST/DELETE JSON bodies, never in a URL.
- Python packages: the B1 list + `argon2-cffi` (see below). Anything else: stop and ask.
  No JWT package, no rate-limit package, no SMS package (all built with the standard
  library + PostgreSQL).
- Tests on `geopost_test` only. Tests must not sleep: pass a clock (a `now()` function
  or dependency) so expiry and rate limits are tested by moving the clock.
- If something blocks you, stop and tell the owner in simple English.

## Package approval
- `argon2-cffi` (password hashing). Install ONLY if the owner's prompt for this round
  says "argon2-cffi OK". If it does not, do item 1 and stop.
- Pin the exact installed version with `==` in `backend/requirements-b1.txt`
  (rename nothing; add a comment line "# B2: argon2-cffi (owner approved 2026-11-27)").
  Its own dependency (`argon2-cffi-bindings`, and `cffi`) may be installed with it; list
  them in the report. If pip fails on Python 3.15 (no wheel), stop and tell the owner.

## Owner decisions this file uses (defaults; the owner can change them later)
- App numbers: `+91` followed by 10 digits starting 6-9. `+999…` numbers (the fake seed
  range) are accepted ONLY when `APP_ENV=dev`.
- Password rules = the app: 8+ characters, at least one letter, at least one number;
  max 128 characters. Argon2id with argon2-cffi's default parameters; rehash on login
  when `needs_rehash` says so.
- Sessions: opaque random token (`secrets.token_urlsafe(32)`), sent as
  `Authorization: Bearer <token>`. Only `sha256(token)` is stored. Residents: 30 days,
  extended on use. Delivery partners and admins: 12 hours, not extended.
- OTP: 6 digits, valid 5 minutes, single use, only the newest code for a phone+purpose
  works, max 5 wrong tries per code. Stored as a salted hash (`hashlib`, compare with
  `hmac.compare_digest`).
- Rate limits (stored in PostgreSQL, keyed by `sha256(phone)`, never the phone itself):
  - OTP send: at least 60 s between sends, max 3 per 15 min and 10 per day per phone;
    max 20 per hour per client IP.
  - Password log-in: after 5 failures in 15 min for a phone, that phone is locked for
    15 min (correct passwords are refused too while locked).
  - Too many: HTTP 429, `{"error":"too_many_tries","retry_after":<seconds>}`.
- Answers never reveal whether a number has an account:
  - `POST /otp/request` always answers 202 `{"sent":true,"retry_after":60}` for a valid
    number (unless rate-limited), even when nothing was sent.
  - A failed log-in always says `{"error":"wrong_mobile_or_password"}` (401) and takes
    about the same time whether the user exists or not (verify against a dummy hash).

## Items (one commit each)

### Item 1: this task file + HANDOFF fixes
- Commit this file as `docs/tasks/B2_LOGIN.md`.
- docs/HANDOFF.md:
  - "Owner to do": add S1 (`docs/tasks/S1_STORE_READINESS.md`, committed `c6ad893`;
    the owner decides when to run it). Update item 6: B1 is pushed (`5a3e90b`).
  - "Next steps" B2 line: add the reviewer test number and the account deletion API.
  - "S23 checks for r8 below" -> "above" (the list is above that line).
- AGENTS.md: replace the stale "Current status" 2026-11-19 bullet with one line pointing
  to the B1 section and HANDOFF.md (do not delete history sections).

### Item 2: passwords module (needs "argon2-cffi OK")
- Install + pin argon2-cffi (see above).
- `backend/app/auth/passwords.py`: `hash_password`, `verify_password` (returns bool,
  never raises to the caller on a wrong password), `needs_rehash`,
  `check_password_rules(password) -> list[str]` (rule names that fail:
  `too_short`, `needs_letter`, `needs_number`, `too_long`).
- Tests: hash is not the password and differs each time; verify true/false; rules;
  128+ characters refused before hashing.

### Item 3: migration 0002 (auth tables + account deletion support)
New Alembic revision `0002`, upgrade AND downgrade, plain SQL like 0001.
- `sessions`: id uuid, user_id -> users ON DELETE CASCADE, token_hash (unique),
  created_at, expires_at, last_used_at, revoked_at (nullable).
- `otp_codes`: id, phone_hash, purpose (`signup` / `login` / `reset` / `setup`),
  code_hash, salt, created_at, expires_at, used_at, wrong_tries (default 0).
  No phone column.
- `auth_tickets`: id, user_id (nullable), phone_hash, purpose (`signup` / `reset` /
  `setup`), ticket_hash (unique), expires_at (10 min), used_at. A ticket proves a fresh
  OTP and is used once.
- `auth_attempts`: id bigint identity, kind (`otp_send` / `login_fail`), key_hash
  (sha256 of the phone, or of the IP for the IP limit), at. Index (kind, key_hash, at).
  Rows older than 2 days may be deleted by the code.
- Account deletion support (decided in chat, see item 7):
  - `user_status` gets the value `deleted`.
  - `users.phone_e164` becomes nullable; CHECK: `status = 'deleted'` OR phone is not
    null; a deleted user has phone, password_hash and display_name all NULL.
  - `houses.owner_user_id`: stays RESTRICT (the code deletes the houses first).
  - `parcels.house_id` -> ON DELETE CASCADE (a deleted house takes its parcels).
  - `access_log.actor_user_id`, `access_log.house_id`, `access_log.parcel_id` ->
    ON DELETE SET NULL. The append-only trigger is changed so that an UPDATE is allowed
    ONLY when every column stays the same except these three link columns turning NULL.
    Any other UPDATE, all DELETEs and TRUNCATE still fail. The log keeps the time, role
    and action, but no longer points at the deleted person or house.
- Tests: upgrade/downgrade; token_hash and ticket_hash unique; the CHECK on deleted users;
  access_log: a normal UPDATE still fails, DELETE still fails, nulling a link by deleting
  the referenced row works; deleting a house deletes its parcels and members.

### Item 4: OTP + rate limits
- `backend/app/auth/otp.py` and `backend/app/auth/limits.py`.
- `OtpSender` interface. `DevLogOtpSender` (only when `APP_ENV=dev`) logs ONE line:
  `DEV OTP for ****4521 (signup): 123456`. In any other APP_ENV there is no sender yet:
  `POST /otp/request` answers 503 `{"error":"sms_not_set_up"}` and nothing is stored.
  (The SMS provider is the owner's later decision.)
- `POST /api/v1/auth/otp/request` `{phone, purpose}`:
  - invalid number -> 422 `{"error":"invalid_mobile"}`.
  - `signup`: send (the account check happens after verify).
  - `login`, `reset`: send only if an active user with that number exists.
  - `setup`: send only if the number is an active `delivery_partner` user with an
    `approved` delivery_partners row and NO password yet.
  - Always the same 202 answer (see "Owner decisions").
- `POST /api/v1/auth/otp/verify` `{phone, purpose, code}`:
  - wrong / expired / used code -> 400 `{"error":"wrong_or_expired_code"}`; the 5th wrong
    try kills the code.
  - `login` -> creates a session: `{"token": "...", "role": "...", "expires_at": "..."}`.
  - `signup`, `reset`, `setup` -> `{"ticket": "..."}` (10 min, single use).
- Tests: every limit above, with a fake clock; code works once; old code dies when a new
  one is sent; no code/phone/token in captured logs except the one dev line (which shows
  only the last 4 digits); 503 when APP_ENV is not dev.

### Item 5: accounts, sessions, roles
All under `/api/v1/auth` unless noted. JSON in, JSON out. Errors are short codes, not
sentences (the app shows its own texts).
- `POST /signup` `{ticket, name, password}`: ticket purpose `signup`; name 1-60 chars
  after trim; password rules (`422 {"error":"weak_password","rules":[...]}`). Creates a
  `resident` (never any other role). If the number already has an account ->
  409 `{"error":"account_exists"}`. Returns a session like log-in.
- `POST /login` `{phone, password}`: residents, partners and admins. Blocked or deleted
  users, users without a password, and partners whose delivery_partners row is not
  `approved` all get the same 401 `wrong_mobile_or_password`. Lock-out rule applies.
- `POST /password/reset` `{ticket, new_password}`: ticket purpose `reset`. Ends ALL the
  user's sessions, then returns a new session.
- `POST /partner/setup` `{ticket, password}`: ticket purpose `setup`; sets the first
  password of an approved partner; returns a session.
- `POST /password/change` (signed in) `{current_password, new_password}`: wrong current
  -> 400 `{"error":"wrong_current_password"}`; ends all OTHER sessions.
- `POST /logout` (signed in): ends this session. 204.
- `GET /api/v1/me` (signed in): `{id, role, display_name, phone_last4}`. Never the full
  phone.
- `backend/app/auth/deps.py`: `current_user` (401 `{"error":"not_signed_in"}` for a
  missing, unknown, expired or revoked token, or a blocked/deleted user) and
  `require_role(*roles)` (403 `{"error":"wrong_role"}`).
- `access_log` rows (actor = the user, no details with phone/password/token):
  `signed_up`, `signed_in`, `password_changed`, `password_reset`, `partner_password_set`,
  `signed_out`. Failed log-ins are NOT logged there (they go to auth_attempts only).
- Tests: each endpoint happy path and errors; a resident token gets 403 on a
  `require_role("admin")` test route (test-only router, not mounted in the real app);
  expired / revoked tokens; partner session ends after 12 h even when used; resident
  session extends on use; password change ends other sessions; reset ends all; signup
  can never create a partner or admin; timing: login for an unknown number still calls
  the dummy verify (test with a spy, not with a stopwatch).

### Item 6: approved partner list, admins, reviewer number
- `python -m app.manage` (local DB only, same safety checks as the seed) with commands:
  - `add-partner --phone +91… --name "…" --hub "…"`: creates (or reuses) the user with
    role `delivery_partner` and an `approved` delivery_partners row. A number that
    already belongs to a resident: refuse (no silent role change).
  - `block-partner --phone …` / `unblock-partner --phone …`: blocking also ends that
    partner's sessions.
  - `add-admin --phone … --name "…"`: admins exist only through this command (no API).
  - Output shows the last 4 digits only. Each change writes an access_log row
    (`partner_added`, `partner_blocked`, `partner_unblocked`, `admin_added`; actor NULL =
    the server console).
  This is the stand-in for the hub's approval screen until the admin website (B5).
- Reviewer test number (for the Play / App Store reviewers):
  - Settings `REVIEW_LOGIN_ENABLED` (default false), `REVIEW_PHONE`, `REVIEW_OTP` in
    `backend/.env` only. Add them to `.env.example` with `REVIEW_LOGIN_ENABLED=false`
    and empty values. Do NOT add them to the owner's `backend/.env` (the owner does it
    before store review).
  - When enabled: `otp/request` for that number with purpose `login` sends nothing and
    `otp/verify` accepts `REVIEW_OTP` (still single use per request, still rate-limited).
    The review account is always a `resident`, can never be a partner or admin, and every
    sign-in writes `review_signed_in` to access_log.
  - Server start fails clearly if enabled with a missing value, or if `REVIEW_OTP` is not
    6 digits, or if `REVIEW_PHONE` belongs to a partner or admin.
- Tests: manage commands (add, reuse, refuse resident, block ends sessions); reviewer:
  off by default (fixed code refused), on: works only for that number and only for
  `login`, never for setup/reset; start-up checks.

### Item 7: account deletion
Google Play and DPDP need a way to delete an account and its data.
- `DELETE /api/v1/me` (signed in) `{password}`: wrong password -> 400
  `{"error":"wrong_current_password"}`. Admins cannot delete themselves here (403;
  done with `app.manage` later).
- In ONE transaction:
  - Resident: delete every house they own (household members and parcels go with it),
    remove them from other households (`household_members.user_id` becomes NULL and the
    row is deleted if it is theirs alone — keep it simple: delete rows where
    `user_id` = them).
  - Delivery partner: set the delivery_partners row to `blocked`; parcels stay (business
    record) but point only at the partner row, which no longer leads to a name or phone.
  - The user row becomes a tombstone: status `deleted`, phone/password_hash/display_name
    NULL. All sessions, OTP codes and tickets for them are deleted.
  - access_log: one row `account_deleted` (actor = the user, written BEFORE the links are
    nulled is not needed: write it with actor NULL and actor_role set).
- Answer 204. After that the old token gets 401, and the number can sign up again as a
  brand-new account.
- Tests: after deletion no row in any table holds the old phone, name, house name, road,
  entrance point or landmarks; access_log rows remain with NULL links and unchanged
  action/time; partner parcels remain; the number can sign up again; admin gets 403.

### Item 8: health text fix + docs
- Make every JSON answer say `Content-Type: application/json; charset=utf-8` (Safari
  showed the `·` in the build label as `Â·`). Test the header.
- Backend build label -> `full-structure · <date> · B2`.
- `backend/README.md`: a "Log in (B2)" section with beginner `curl` examples for the dev
  flow (request OTP, read the `DEV OTP` line in the server window, verify, `GET /me`,
  log out), `app.manage add-partner`, and how the reviewer number is switched on.
  Never put a real number in the README (use `+99900000099` style fake numbers).
- AGENTS.md: new "Backend B2" section (what, commits, test counts, NOT TESTED).
- docs/HANDOFF.md: state + next step B3.

## Report at the end (simple English)
Commits (hash + title), installed package versions, test counts for both checks, the
health response, a short dev log-in walkthrough you actually ran (with the code shown as
`******`, never the real code), anything NOT done or NOT TESTED, and the exact commands
the owner runs to check it himself.

## Not in B2 (later)
- Real SMS (provider + cost: owner decides), masked calls.
- B3: the resident's own house data API, photo storage. Make household
  `phone_last4` match the fake +999 seed numbers then (they do not match now).
- B4: delivery data (assigned only, access ends on complete, every view logged); seed
  points with sensible fake distances.
- B5: admin website (replaces `app.manage` for partner approval).
- Phone access to the server, HTTPS, the Pi, backups, phone encryption at rest.
- Switching the Flutter app to the server.
