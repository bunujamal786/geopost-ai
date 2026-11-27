# Task R9: offline messages (S23 test results, 27 Nov 2026)

Written in chat on 2026-11-27 from the owner's first real S23 test of the r8 build.
Read docs/HANDOFF.md, docs/design/FLOW.md and AGENTS.md first. Frontend only, demo data,
no new packages. The backend is not touched.

## S23 results (owner, 27 Nov 2026, build `full-structure · 2026-11-25 · r8`)
58 of 68 checks PASS on the Samsung S23 Ultra: sign-up / log-in / passwords / OTP / forgot
and change password, no "Save password?" prompt, GPS and GPS denied, entrance pin (pinch
and pan do not move it, drag works), Photon suggestions, Nominatim Search, keyboard layout,
gate photo, call checkbox, ID issued, Home, Share, Navigate, owner edits, Profile,
Household (all), delivery partner (entry, first-time set-up, password/OTP/forgot, Today,
Search incl. full-number refusal, Best match, Save/Don't save, Delivery house, Last 50
metres, Proof, Call resident, calls not allowed, Access activity, mode remembered, Log out),
Malayalam Welcome, back button. Satellite button hidden (correct: no Esri key).
Not tested / skipped: road chip, About your house required fields, map pre-fill, HEIC,
Scan toggles, "Delivery completed" text, the 15 GPS tests.
**Two bugs (both: no feedback when the phone is offline):**

1. **Entrance pin suggestions offline.** Airplane mode ON (Wi-Fi off), typed a word never
   typed before, waited 10 s: NOTHING appeared under the search box. Expected
   "Press Search to look it up" (r7). The code path (`reg_pin_screen.dart`
   `_runSuggest` -> `pressSearchHint`, `photon_client.dart` 8 s timeout) looks right in
   tests, so find why it does not show on the device (e.g. the error text hidden while
   the keyboard is open, the hint cleared by a later `_onSearchChanged`, the result list
   area not drawn when empty, or the network error taking longer than the timeout).
2. **Map tiles offline.** Network off: the map is blank and NO "Map tiles could not load"
   message appears (same as the emulator note in HANDOFF r3: no banner within ~12 s
   without DNS). Expected the `osm_tiles.dart` message on every OSM map screen
   (entrance pin, Navigate, Delivery house).

## Rules
- Branch `full-structure`. Do NOT push. One commit per item. Add files BY NAME only.
- Before EVERY commit: `mobile/tool/check.sh` AND `backend/tool/check.sh` pass.
- Backups before edits. No new packages. No coordinates or typed search text in logs.
- Do not change the map provider rules, the drag pin, or any r8 sign-in behaviour.
- If the cause cannot be found without the phone, say so and describe what to check on
  the S23 instead of guessing.

## Items (one commit each)

### Item 1: this task file + HANDOFF S23 results
- Commit this file as `docs/tasks/R9_OFFLINE_MESSAGES.md`.
- docs/HANDOFF.md: add "S23 test results 27 Nov 2026" (the summary above, short), mark
  r3-r8 as tested on the S23 except the listed not-tested items, and add the two bugs to
  "Known gaps" until fixed. AGENTS.md: one line in "Current status".

### Item 2: suggestions offline hint
- Find and fix the cause of bug 1. The hint must appear within 10 s of the last
  keystroke when the phone has no network (also when the request fails at once, e.g.
  no DNS), and stay until the text changes or Search is pressed.
- Widget tests: network error at once, timeout, keyboard open, a later keystroke with a
  cached word does not hide a real failure for a new word.

### Item 3: map tiles offline message
- Make the "Map tiles could not load..." message appear on every OSM map screen when
  tiles fail, within about 5 s, including when the failure is "no DNS / no network" and
  when NO tile ever loaded. Hide it again once a tile loads. Do not block map use (the
  drag pin and Confirm keep working).
- One shared helper for the three screens if that is simpler; keep their layouts.
- Widget tests with a fake tile provider that fails at once, fails after a delay, and
  recovers.

### Item 4: build label + docs
- App build label -> `full-structure · <date> · r9`.
- HANDOFF: "S23 checks for r9" (only: the two offline checks above, plus a quick
  re-check of entrance pin search online and the drag pin). AGENTS.md: r9 section.

## Report at the end (simple English)
Commits, test counts for both checks, the cause found for each bug (in plain words),
what the owner should test on the S23, and anything NOT done or NOT TESTED.
