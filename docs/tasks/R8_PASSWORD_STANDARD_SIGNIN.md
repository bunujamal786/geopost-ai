# Task r8: standard sign-up and log-in with a password (+ OTP option)

Owner decision 2026-11-24 (replaces r7 item 2 "one-time code only"): the
owner wants a password, in the standard format, with OTP as an option.
Frontend only, demo data, NO backend, NO new packages.
Read docs/HANDOFF.md, docs/design/FLOW.md and AGENTS.md first.

## Rules for this round
- Branch `full-structure`. Do NOT push. One commit per item.
- Before EVERY commit: `mobile/tool/check.sh` passes.
- Do not touch `docs/tasks/B1_BACKEND_FOUNDATION.md`.
- Backups under `backups/<date>-r8-before-edit/`.
- Passwords: never logged, never in a route/URL, never written to
  shared_preferences or files, never shown in error text. Demo keeps
  nothing (the demo accepts any password that meets the rules).
- Keep the r6 autofill rule: every AutofillGroup uses
  `onDisposeAction: AutofillContextAction.cancel` (the app never asks
  Android to save). Fields may still offer suggestions.
- Build label `full-structure · <date> · r8` (last item).

## Final design (owner approved)
SIGN UP
1. Mobile number -> "Send code"
2. Otp (6 digits)
3. "Create your account": Your name + Create password + Confirm password
4. Consent -> HomeNew

LOG IN
- Mobile number, Password (Show/Hide), "Log in"
- "Forgot password?"
- "Log in with OTP instead"

FORGOT PASSWORD
- Mobile -> Otp -> "Set a new password" (New + Confirm) -> Log in done

## Items (one commit each)

### Item 1: task file
Commit this file.

### Item 2: Welcome + Log in screen
- Welcome: primary button "Create account" and outline button "Log in".
  Keep the small link "Delivery partner? Sign in here". (Replaces r7's single
  "Continue with mobile number".) Malayalam strings: drafts, mark for native
  review.
- Log in (resident): title "Log in", eyebrow "WELCOME BACK". Mobile (+91,
  autofill telephoneNumberNational), Password (obscured, Show/Hide 48 px,
  autofill `AutofillHints.password`), button "Log in", links "Forgot
  password?" and "Log in with OTP instead", and "New here? Create account".
- "Log in" validates: valid Indian mobile; password not empty. Wrong format
  -> short error under the field. Demo: any password of 8+ characters logs
  in; shorter -> "Wrong mobile number or password." (never say which one).
- "Log in with OTP instead" -> Otp (the r7 path) -> Home.
- Tests: fields present; Show/Hide; errors; both log-in paths reach Home.

### Item 3: Create account (sign up)
- From Welcome "Create account" or "New here? Create account": screen
  "Create account" with Mobile + "Send code" -> Otp -> new screen
  "Create your account": Your name (autofill `name`), Create password
  (autofill `newPassword`), Confirm password, button "Create account".
- Password rules shown under the field as a live checklist: at least 8
  characters; at least one letter; at least one number. "Create account"
  is disabled until the rules pass and both passwords match ("Passwords
  don't match").
- The name entered here becomes the Profile name (Home, Settings,
  Household follow it, as since r5).
- Then Consent -> HomeNew (registration flow unchanged).
- Tests: rules checklist; mismatch; disabled/enabled; name reaches Profile;
  route order Welcome -> mobile -> Otp -> Create your account -> Consent.

### Item 4: Forgot password
- "Forgot password?" -> "Reset password": Mobile -> "Send code" -> Otp ->
  "Set a new password" (New + Confirm, same rules and checklist,
  autofill `newPassword`) -> message "Password changed" -> Home (logged in).
- Tests: full path; rules; mismatch.

### Item 5: Settings
- Settings > "Change password" comes back (r4 removed it): Current
  password, New, Confirm (same rules). Demo: current must be 8+ chars.
  "Password changed".
- Profile details unchanged (mobile masked, not editable).
- Tests: rules; success message.

### Item 6: Delivery partner sign-in
- Partner mode Log in: same screen, title "Delivery partner sign in", note
  "Only partners added by your hub can sign in." Mobile + Password +
  "Log in with OTP instead" + "Forgot password?". NO "Create account" link
  (partners never sign up themselves).
- First-time partner: link "First time? Set your password" -> Mobile -> Otp
  -> "Set your password" (New + Confirm, same rules) -> Today. (The server
  will later allow this only for numbers on the hub's approved list.)
- Tests: no Create account in partner mode; first-time path reaches Today;
  password and OTP paths reach Today.

### Item 7: docs + build label
- FLOW.md: replace the r7 OTP-only sign-in with this design.
- HANDOFF.md / AGENTS.md: r8 section, test count, NOT TESTED on the S23;
  note for B2: passwords are hashed on the server (Argon2), login attempts
  rate-limited, OTP still used for sign-up, reset and the OTP log-in.
- Build label `full-structure · <date> · r8`.

## Report at the end (simple English)
Commits (hash + title), test count, files changed, anything not done or
decided by you, and a short S23 check list.
