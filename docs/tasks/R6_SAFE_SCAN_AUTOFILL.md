# Task r6: Safe keyboard autofill + "Save this match?" after Scan

Owner decision 2026-11-23: "Safe and legal first." Frontend only, demo data,
NO backend, NO new packages, NO real label reading (OCR) yet.
Read docs/HANDOFF.md, docs/design/FLOW.md and AGENTS.md first.

## Rules for this round
- Branch `full-structure`. Do NOT push. One commit per item.
- Before EVERY commit: `mobile/tool/check.sh` passes.
- No new packages. Use only Flutter's own `autofillHints`, `AutofillGroup`
  and TextField options.
- Never show coordinates. Phone numbers: last 4 digits only on delivery screens.
- Update the build label to `full-structure · <date> · r6` (last item).
- If something in this task conflicts with FLOW.md, stop and ask.

## Decisions to record (owner, 2026-11-23)
1. Label scan: the label PHOTO is never saved (not in the app, not in the
   gallery, not uploaded). The label TEXT (name, address, phone) is NOT kept
   either. It is used only to find the matching assigned parcel. Only the
   MATCH is saved (which parcel, which house, time), and only if the delivery
   partner taps "Save match". The read text is cleared from memory when the
   partner leaves the scan flow.
2. Keyboard autofill: the resident's OWN forms may offer the phone's autofill
   suggestions (above the keyboard). The app never asks Android to SAVE new
   autofill data.
3. Forms about OTHER people (Add member, Edit member) and every delivery-partner
   field must NOT offer autofill, and the keyboard must not learn what is typed
   there (customer names and phone numbers).
4. LATER, not in r6: suggesting a resident's address from server data. Allowed
   only for the resident's own OTP-verified number, never by name, address text
   only (the resident still places the pin), only after backend B3 and a DPDP
   legal check.
5. Real label reading (ML Kit for English first, Tesseract later for Malayalam)
   comes after the backend (B4). Scan reading stays DEMO in r6.

## Items (one commit each)

### Item 1: task file
Commit this file as `docs/tasks/R6_SAFE_SCAN_AUTOFILL.md`.

### Item 2: autofill on the resident's own forms
- Wrap each form below in an `AutofillGroup`. Add `autofillHints`:
  - Login (resident and partner mode): mobile -> `AutofillHints.telephoneNumberNational`
  - Otp: code -> `AutofillHints.oneTimeCode`
  - Settings > Profile details: name -> `AutofillHints.name`
  - RegAddress (About your house): road -> `AutofillHints.streetAddressLine1`,
    area -> `AutofillHints.streetAddressLine2`, PIN -> `AutofillHints.postalCode`.
    House name: no hint.
- Do NOT call `TextInput.finishAutofillContext(shouldSave: true)` anywhere.
  If a context must be closed, use `shouldSave: false`.
- Pre-filled values from the map (road/area/PIN) still win. Autofill only
  helps when a field is empty.
- Tests: each field above has the expected hint, and no code path calls
  finishAutofillContext with shouldSave true.

### Item 3: no autofill, no keyboard learning on other people's data
- Add member, Edit member details (name, mobile): no `autofillHints`,
  `enableSuggestions: false`, `autocorrect: false`,
  `enableIMEPersonalizedLearning: false`.
- Delivery partner: Today search box, Search screen box, What we read edit
  fields, "Type or search" on Scan, any Proof text field: same four settings.
- Tests: these fields have no autofill hints and personalised learning is off.

### Item 4: "Save this match?" after Best match
- What we read: each field (Name, House, Area, PIN, Phone) can be edited by
  the partner before "Find the house" (fix reading mistakes). Phone shows and
  is matched by last 4 only.
- Best match: when the partner taps "Open this house", show a bottom sheet:
  - Title: "Save this match?"
  - Body: "<House name> · parcel for <recipient>" and the checks that matched.
  - Note: "Only the match is saved. The label photo and the label text are
    not kept."
  - Buttons: "Save match" (primary) and "Don't save".
  - Both buttons then open Delivery house (as today). "Save match" marks the
    parcel "Label checked" (word + icon chip on Today and Delivery house,
    demo, in memory). "Don't save" saves nothing.
- Leaving the scan flow (back to Today, Save, Don't save, or "Scan again")
  clears the read label text from memory. Nothing from the label is written
  to shared_preferences, files or logs.
- Scan screen: add the line "Photo and label text are not kept. Only the
  match is saved." near the shutter.
- Tests: sheet appears; Save sets "Label checked"; Don't save does not; read
  text is cleared after each exit; no label text in logs or storage.

### Item 5: docs + build label
- FLOW.md: add the decisions above (Delivery partner section and Decisions).
- HANDOFF.md and AGENTS.md: r6 section (what was built, test count, NOT
  TESTED on the S23). Record decision 4 (address suggestion later) under
  open/later items.
- Build label `full-structure · <date> · r6`.

## Report at the end (simple English)
Commits (hash + title), test count, the files changed, anything NOT done,
and a short list of what the owner should check on the S23.
