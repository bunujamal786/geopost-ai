# Task r7: Owner feedback before the backend (2026-11-24)

Frontend only, demo data, NO backend, NO new packages (use the existing
`http` package). Read docs/HANDOFF.md, docs/design/FLOW.md and AGENTS.md first.

## Rules for this round
- Branch `full-structure`. Do NOT push. One commit per item.
- Before EVERY commit: `mobile/tool/check.sh` passes.
- Do not touch `docs/tasks/B1_BACKEND_FOUNDATION.md` (leave it untracked).
- Never show coordinates. Delivery screens: phone last 4 digits only.
- Keep the r6 rules: no autofill save prompt; no keyboard learning on other
  people's data or delivery fields.
- Make backups under `backups/<date>-r7-before-edit/`.
- If something here conflicts with FLOW.md, this task wins (owner decision);
  update FLOW.md in the last item.

## Item 1: task file
Commit this file.

## Item 2: one-time code only (no password login)
Owner: "Login should go straight to OTP. No separate password login."
- Login (resident and delivery-partner mode): only the mobile number and one
  button "Send code". It opens Otp. Remove the password field, "Forgot
  password", and "Log in with a one-time code" (it is now the only way).
- Keep Otp as it is (demo: any 6 digits, `AutofillHints.oneTimeCode`).
- Remove now-unused password code and its tests. Keep the demo notice.
- Tests: Login has no password field; "Send code" goes to Otp in both modes;
  an invalid mobile shows the error and stays on Login.

## Item 3: entrance pin search shows suggestions while typing
Owner: "Suggestions should appear while I type, not only after full search."
Nominatim's public server does not allow search-as-you-type, so do NOT call
Nominatim while typing.
- Add `PhotonClient` (`lib/maps/photon_client.dart`) for the public Photon
  server `https://photon.komoot.io/api` (OSM data, made for
  search-as-you-type). Terms: fair use, may be throttled, no availability
  guarantee. So:
  - request only after 3+ characters and a 500 ms typing pause;
  - at most 1 request per second; cancel/ignore older replies;
  - bias results to the pilot area (`lat`/`lon` of the pilot centre) and
    limit to India/Kerala with `bbox`; `limit=5`; app User-Agent;
  - in-memory cache for the session; never log the typed text.
- Show up to 5 suggestions under the search box while typing (same list
  style as now, above the keyboard). Tapping one moves the pin and map as
  today.
- Pressing Search on the keyboard still runs the existing Nominatim search
  (fallback). If Photon fails: no error popup, just "Press Search to look it
  up".
- Keep reverse lookup (road chip) on Nominatim, unchanged.
- Write in AGENTS.md: the public Photon server is for development and the
  small pilot only; later we self-host Photon with the backend.
- Tests (fake HTTP): no request under 3 characters; one request after the
  pause; old replies ignored; tap moves the pin; Photon failure shows the
  hint; Search key still uses Nominatim; no coordinates shown.

## Item 4: About your house: every field required + gate photo here
Owner: "Continue only when everything is filled. Photo is hard to find now;
put it on About your house."
- Required: House name, Road, Area / locality, PIN (exactly 6 digits).
  "Continue" stays disabled until all four are valid. Show a short hint
  under an empty field only after the user has touched it.
- Map pre-fill rules from r6 stay (map value kept; autofill only if empty).
- New section "Gate photo" on the same page: "Take" (camera) and "Upload"
  (gallery), same code as Photo and landmarks (image_picker, metadata
  removed, JPEG/PNG only). Small preview with "Remove".
  - The gate photo is OPTIONAL here (so a broken camera never blocks
    registration), with the line "Helps the delivery partner find your gate."
  - If skipped: Home's "Your house" card shows "Add gate photo" (48 px) that
    opens Photo and landmarks.
  - A photo added here appears on Photo and landmarks (same house record).
- Edit mode (House ID > More options > Edit house details): same required
  rules; no gate-photo section there (photos are edited on Photo).
- Also make Photo and landmarks easy to find: a "Gate photo & landmarks" row
  on the Home "Your house" card (not only under More options).
- Tests: Continue disabled until all 4 valid; PIN must be 6 digits; photo
  optional; skipped photo shows "Add gate photo" on Home; photo added here
  shows on Photo and landmarks.

## Item 5: "Call resident" for the delivery partner (privacy-safe, demo)
Owner: "Add a call option for the delivery partner."
Rule: the delivery partner must NEVER see the resident's full number, and
the resident's number is never put in the phone dialer from this app.
Real calls will go through a masked-calling service on the server later
(both numbers hidden; owner decides the provider and cost then).
- Resident consent: on About your house add an unticked checkbox
  "Delivery partners may call me about a parcel. My number stays hidden."
  Same switch in Settings > Delivery partner access ("Allow calls"),
  withdrawable any time.
- Delivery house and Last 50 metres: "Call resident" is ACTIVE only when the
  parcel is assigned to this partner, still open, and the resident allowed
  calls. Otherwise disabled with the reason ("Resident has not allowed
  calls" / "Delivery completed").
- Tap -> sheet "Call <first name>? Both numbers stay hidden." -> "Call" /
  "Cancel". In the demo, "Call" shows "Demo: calls connect when the server is
  ready." and writes "Call requested" to the access log (resident sees it in
  Access activity). No dialer, no number anywhere.
- Code: a `CallService` interface + `DemoCallService` in demo_data.dart, so
  the backend round only swaps the service.
- Tests: disabled without consent; active with consent on an open assigned
  parcel; disabled after Complete; sheet shows no digits; access-log entry
  written; no `tel:` launch anywhere in the code.

## Item 6: docs + build label
- FLOW.md: OTP-only login, Photon typing suggestions, About your house rules
  and gate photo, call consent and masked-call rule.
- HANDOFF.md and AGENTS.md: r7 section (built, test count, NOT TESTED on the
  S23); add to "later": self-host Photon; masked-calling provider decision.
- Build label `full-structure · <date> · r7`.

## Report at the end (simple English)
Commits (hash + title), test count, files changed, anything not done or
decided by you, and a short S23 check list.
