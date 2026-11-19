# GEOPOST AI: handoff note (2026-11-19)

Read this first in a new chat, then docs/design/FLOW.md and AGENTS.md.

## Product
Postal address intelligence. Digital House ID (GP-XXX-XXX-XXX), opaque QR token, resident-confirmed entrance, delivery-partner last-mile. Pilot: Mongam, Manjeri, Malappuram, Kerala. Stack: Flutter + FastAPI + PostgreSQL/PostGIS + OSM. Zero budget.
Main aim: a delivery partner finds the house quickly. Resident only (1) marks the house, (2) gives household details. One consent at install covers delivery-partner access and directions.

## Rules (do not break)
- Never show or log coordinates. QR holds an opaque token only.
- No paid API or billing without the owner's explicit approval. No secrets in code. Never commit .env or key files.
- Repo stays Private. Claude Code must not push unless told.
- "Fixed" by Claude Code is not PASS. The owner must test on the real phone (Samsung S23 Ultra).
- Blur real home location in screenshots shared in chat.

## State
- Design canvas: 38 screens, finished. Files in docs/design (FLOW.md wins over BUILD_FULL_APP.md).
- Branch full-structure (not pushed): Parts A to E built with demo data, 261 tests pass.
- NOT verified on a real phone: everything. S23 was not visible over USB (use a data cable, File transfer, allow USB debugging).
- Known gaps: address pre-fill empty (no backend lookup), entrance-picker search shows "Search is not available right now" (cause not yet reported), camera/label read/offline/admin login are demo stand-ins, Malayalam only on Welcome (needs native review), resident-delivery consent link needs backend.
- GPS test sheet: all 15 stay NOT TESTED until rerun on the S23.

## Open decisions
1. Map data: OSM has no road near the owner's house. Options: add the road in OSM (free), Google Maps (needs billing account/card, pilot cost likely near zero but not guaranteed, set budget alert and restrict the key), Esri satellite (terms not yet checked), Indian providers such as Mappls or Ola Maps (not yet checked), or a pasted/shared Google Maps link fallback (no key).
2. Keep two GPS readings, or reduce to one (final pin is placed by the resident anyway).
3. Welcome pictures must have no dots (report said dot-tap exists: verify and remove).

## Next steps
1. Send Claude Code the latest merged prompt (search cause first, no-road-name handling, Nearby landmark field, map option with OSM fallback, Welcome without dots).
2. Connect the S23 and run: Welcome, Login, OTP (any 6 digits), Consent, GPS, entrance pin, details, review, ID issued, Household; then /delivery, Rose Cottage, Start navigation.
3. Rerun the 15 GPS tests on the S23 and record real numbers and dates.
4. Later: merge full-structure to main when the owner says, backend, auth, security, admin web, legal review of the consent wording (DPDP), check Mongam OSM detail.

## Links
- Design canvas: https://claude.ai/artifact/8b9bXygKRqmxtgp5Wheqgh
- GPS test sheet: https://claude.ai/artifact/5cFWbgdJ8Z9CLz2jhYx2Ph
- Repo: https://github.com/bunujamal786/geopost-ai (Private)
- Untracked leftover: docs/design/_to_delete_LanguageFirst.html (delete manually).
