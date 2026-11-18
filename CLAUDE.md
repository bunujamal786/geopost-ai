# CLAUDE.md — GEOPOST AI

The full project memory, rules and roadmap live in `AGENTS.md` in this folder.
Read `AGENTS.md` first and follow it exactly. Rules that matter most:

- Ask before any change that is large, risky or hard to undo; show errors before fixing.
- Back up a file (timestamped copy in `backups/`) before editing it.
- Never present a hand-placed pin as a GPS fix. Keep the three location values separate.
- Never put coordinates in QR codes, logs or public endpoints.
- No paid API, billing or subscription without the owner's explicit approval.
- Mark tests PASS, FAIL or NOT TESTED. Emulator results never count as real-device GPS results.
- Stage 5 and later must not start until the owner approves.

Build guide (stages, database, API, security, testing): `GEOPOST_AI_Build_Guide_0_to_100.pdf`.
