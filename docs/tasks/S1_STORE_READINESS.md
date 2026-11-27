# Task S1: Store readiness (Google Play + App Store), app side only

Owner request 2026-11-27: "avoid App Store and Play Store rejection".
Read docs/HANDOFF.md, docs/design/FLOW.md and AGENTS.md first.

## Important: what this round does NOT do
- The app still runs on DEMO data (no backend). Both stores reject demo /
  placeholder apps and apps whose login cannot work for the reviewer.
  So the app is NOT submitted after this round. This round fixes the app
  settings now, so the first real submission (after backend B2-B4) passes.
- Do NOT change `applicationId` / bundle id. The owner picks the final one
  before the first upload (it can never be changed after upload).
- No new Flutter packages. No backend changes. Do not touch B1 files.

## Rules
- Branch `full-structure`. Do NOT push. One commit per item.
- `mobile/tool/check.sh` must pass before every commit. Backups before edits.
- Commit only this task's files. Never add "Claude outputs/",
  docs/design/_to_delete_LanguageFirst.html, geopost_one_app_two_modes.png
  or docs/tasks/B1_BACKEND_FOUNDATION.md.
- Never create, print or commit a keystore, password or key.properties.
- Build label: `full-structure · <date> · S1`.

## Items (one commit each)

### Item 1: Android release safety
- Found: `android:usesCleartextTraffic="true"` is in src/main/AndroidManifest.xml
  (so it applies to the release build). Move it to the debug (and profile)
  manifest only, so release allows HTTPS only. Check every URL the app
  calls is https.
- Found: the release build is signed with the DEBUG key (build.gradle.kts).
  Google Play refuses debug-signed uploads. Change release signing to read
  `mobile/android/key.properties` (storeFile, storePassword, keyAlias,
  keyPassword). If key.properties is missing, a RELEASE build must fail with
  a clear message (never fall back to the debug key). Debug builds unchanged.
  Add `key.properties`, `*.jks`, `*.keystore` to .gitignore and check with
  `git check-ignore`.
- Report the real values Flutter uses for compileSdk, targetSdk and minSdk
  (for example from the merged release manifest). Google Play needs
  targetSdk 36 (Android 16) or higher for new apps since 31 Aug 2026.
  If it is below 36, stop and tell the owner.
- Targeting Android 16 forces edge-to-edge (the app draws behind the status
  and navigation bars). Check on the emulator that no screen's top bar or
  bottom buttons are hidden behind the system bars; fix with SafeArea where
  needed.

### Item 2: iOS settings
- `CFBundleDisplayName` is "Geopost Ai": change it to "GEOPOST AI".
- Add `NSPhotoLibraryUsageDescription` (image_picker gallery): "GEOPOST AI
  lets you choose a photo of your gate or house. Location data is removed
  from the photo."
- Location text: "GEOPOST AI uses your location only while you mark your
  house entrance, so delivery partners can find your gate." Camera text OK.
- Add `ios/Runner/PrivacyInfo.xcprivacy` (Apple privacy manifest): no
  tracking, no tracking domains; collected data types: phone number, name,
  precise location, photos, user ID (all linked to the user, used for app
  functionality, not for tracking); required-reason API: UserDefaults
  (CA92.1, used by shared_preferences). Add it to the Runner target in
  project.pbxproj. iOS cannot be built here (no Xcode/CocoaPods): mark
  NOT TESTED.

### Item 3: privacy policy and terms links (placeholders, no invented URL)
- New `lib/app/legal_links.dart` with `kPrivacyPolicyUrl` and `kTermsUrl`,
  both empty strings for now (the owner gives the real URLs later).
- Show "Privacy policy" and "Terms" rows in Settings, and links on Consent
  and Create account. While a URL is empty: show "Privacy policy (coming
  soon)" and do nothing on tap. When set: open it in the browser
  (url_launcher, already in the app).
- Test: the rows exist; an empty URL never opens anything.

### Item 4: account deletion (store rule), frontend part
- Both stores require that a user who creates an account in the app can
  START account deletion inside the app, and that it is easy to find.
- Settings > "Delete my account" already exists (demo). Make the flow
  complete: explain what is deleted (account, house record, household
  members you added, photos) and what is kept for a time by law (access
  log), ask to confirm, then the demo signs out and shows "Deletion
  requested". Delivery partner mode: "Request account deletion" (the hub
  removes partner accounts), same confirm.
- Add a `deleteAccount()` method to AuthRepository (demo implementation).
- Add to the B2/B3 notes in HANDOFF.md: the server deletes the account and
  its data; a public web page for deletion requests is also needed for
  Google Play.

### Item 5: no debug or admin screens in the store build
- Check `/dev/screens` and all `/admin` routes are unreachable in a release
  build (kReleaseMode). The admin becomes a separate web app later (B5).
- Check no `print` / `debugPrint` writes phone numbers, names or locations.
- pubspec `description:` is still "A new Flutter project." Change it to
  "GEOPOST AI - digital House ID and entrance pin for deliveries."

### Item 6: docs
- New `docs/STORE_CHECKLIST.md`: what the app does now (items 1-5), plus
  the owner list below, copied as it is.
- Update AGENTS.md (new S1 section) and HANDOFF.md. Also fix their stale
  lines: r4-r8 ARE pushed (origin/full-structure = fe67570), and the backend
  was approved on 2026-11-23.

## Report at the end (simple English)
Commits (hash + title), test count, the real compileSdk / targetSdk /
minSdk, what was NOT done or NOT TESTED.

## Owner list (manual, not code) - copy into docs/STORE_CHECKLIST.md
1. Decide the final package name / bundle id (for example com.geopostai.app).
   It cannot be changed after the first upload.
2. Google Play Console account: personal (one-time USD 25; a new personal
   account must run a closed test with at least 12 testers opted in for
   14 days in a row before production) or organisation (needs a D-U-N-S
   number; no 12-tester rule). The Mongam pilot residents and partners can
   be the 12+ testers.
3. Apple Developer Program (USD 99 per year), only when iOS is started.
4. Create the upload keystore yourself (keytool). Keep the passwords in a
   password manager and keep 2 backups off the Mac. Losing it blocks updates.
5. Publish a privacy policy page and an account-deletion request page on a
   public website (needed by both stores and by the DPDP Act). Legal check.
6. Reviewer access (needs backend B2): a reviewer test number with a fixed
   OTP that works only for that number, one reviewer resident account and
   one reviewer delivery-partner account with demo parcels. The reviewer
   account must not really be deleted. Put the logins in "App access"
   (Play) and "App Review Information" (Apple).
7. Play Console forms: Data safety, content rating, target audience (18+),
   app category, location permission foreground only, ads: none.
8. Store listing: app icon 512 px, feature graphic, 4+ phone screenshots
   (blur real houses), short and full description.
9. Submit only after the backend works (B2-B4) and the S23 tests pass.
