# GEOPOST AI — Project Memory

Last checked: 2026-11-16

## Purpose and confirmed product decisions

- GEOPOST AI is a digital address intelligence system for helping authorized delivery and service workers locate the correct house or building.
- The house/location is the primary entity. Resident records and contact details must remain separate and access-controlled. GPS alone does not prove ownership or occupancy.
- Initial product: citizen house-location registration, beginning with a small, consent-based Kerala pilot. The Manjeri–Mongam KML at `mobile/assets/images/maps/my area.kml` is the confirmed pilot file.
- **Budget (updated 2026-11-19, owner decision):** OSM + Nominatim is the main map. Google Maps is built but switched off: no Google key and no Google billing (the Google Cloud free trial needs a prepayment; all billing accounts are closed). Google turns on only if a key is added to `mobile/.env` later. The owner would create any account, billing, budget alert and key themselves; Claude Code must never sign up, add billing or create keys. Otherwise prefer free/open-source options, and never use any other paid service without explicit user approval. Do not claim customer, government, or funding commitments that have not been confirmed.
- Preserve existing features, dependencies, and assets. Inspect relevant files and make backups before edits; implement in small stages and run `flutter analyze` after each stage.
- Read this file and inspect the relevant existing code before starting each task. Update this file after meaningful milestones or confirmed decisions. Keep facts, assumptions, and pending work distinct.

## Current architecture and technologies

- **Mobile:** Flutter/Dart app in `mobile/`, package `geopost_ai`. Environment constraint is Dart `^3.13.7`; checked local toolchain is Flutter 3.47.9 / Dart 3.13.7.
- **Active mobile flow:** `mobile/lib/main.dart` contains the welcome and citizen-registration UI, separate initial and entrance GPS capture, accuracy feedback, address search, a location review, and final citizen confirmation. House entrance selection opens `mobile/lib/maps/house_map_screen.dart` using the `osm_map` import prefix. The previous inline map screen and its static Sentinel overlay remain inactive; retain existing dependencies/assets until separately reviewed and approved for removal.
- **OpenStreetMap house picker:** `mobile/lib/maps/house_map_screen.dart` uses the existing `flutter_map` dependency and Stage 1 KML loader. It displays standard OpenStreetMap raster tiles, the KML polygon, all 24 point records and four full routes, GPS recentering with accuracy and an optional callback to retain the entrance GPS reading, existing FastAPI/Geoapify address search, manual/dragged entrance placement, zoom/pan, north reset, coordinate copy, and confirmation returning `latlong2.LatLng`. It does not instantiate a Google native map view. There are no satellite/hybrid choices because no verified zero-cost and legally usable imagery source is configured.
- **Location capture model/service:** `mobile/lib/location/location_capture.dart` contains the device GPS adapter, permission/service handling, timestamped readings, accuracy bands, nominal point-separation helper, and in-memory `HouseLocationCapture`. It does not persist or send coordinates; persistence is pending Stage 5.
- **KML:** `mobile/lib/maps/kml_pilot_loader.dart` parses the KML asset using `xml` and converts KML longitude,latitude tuples to named coordinates. The validated data contains one polygon, 24 point records, and four routes. The Google overlay conversion retains the outside point and complete route geometry and can fit the full geometry bounds.
- **Backend:** `backend/main.py` is a FastAPI service. The mobile client calls `/api/v1/geocoding/search`; the backend reads `GEOAPIFY_API_KEY` from `backend/.env` and calls Geoapify when configured. Never read, print, or copy secret values into project memory. `backend/requirements.txt` lists FastAPI, Uvicorn, httpx, and python-dotenv.
- **Database and future products:** `database/` currently has no schema files. PostgreSQL/PostGIS and SQLite offline storage are intended architecture, not implemented. A React/TypeScript web dashboard is a future plan, not implemented. No resident, delivery-agent, or officer production system is established by the current prototype.
- **Current Flutter dependencies:** `geolocator`, `flutter_map`, `latlong2`, `http`, `xml`, and `google_maps_flutter`; see `mobile/pubspec.yaml` and `mobile/pubspec.lock` for exact constraints/resolutions. `google_maps_flutter` is retained but is not imported or instantiated by app/test source; Android's generated registrant still registers the plugin. Do not remove dependencies or either map asset unless a later approved cleanup demonstrates the replacement builds and preserves required features.

## Project folders

```text
backend/                 FastAPI source, requirements, local .env, local venv
database/                Reserved; no schema files yet
docs/architecture/       System architecture document
docs/design/              UI/UX plan
docs/requirements/        SRS
mobile/assets/images/     Sentinel image and confirmed Manjeri–Mongam KML
mobile/lib/main.dart      Active Flutter app and current map flow
mobile/lib/main_backup.dart  Existing backup copy; inspect before relying on it
mobile/lib/location/      Device GPS capture service and in-memory location record
mobile/lib/maps/          KML loader and active OpenStreetMap picker
mobile/test/              KML, overlay, location-service, and registration widget tests
backups/                  Stage 1, Stage 2 review, and Stage 3 pre-edit snapshots
```

## Privacy, cost, and service constraints

- Keep residential locations and resident information private by default. Collect only necessary data, provide correction/deletion paths, and limit access by role and purpose.
- **Maps (current, 2026-11-19):** OSM + Nominatim is the main map on every map screen (entrance pin, Navigate, Delivery house). Google Maps is built but switched off (no key, no billing); `lib/maps/map_provider.dart` uses Google on every map screen only if a key is added to `mobile/.env` later, decided once per app session, with OSM again if Google rejects the key. One provider per screen; Google content never on an OSM map. The key lives only in `mobile/.env` (git-ignored), read at build time (`flutter run --dart-define-from-file=.env`; Gradle reads the same file for the Maps SDK manifest entry). **One key must have all three APIs enabled: Maps SDK for Android, Places API (New), Geocoding API.** The session key check uses Geocoding only, so it does not prove the Maps SDK works. When OSM is used: OSM's public tile service is donation-funded, best-effort, and has no SLA; follow its current [tile usage policy](https://operations.osmfoundation.org/policies/tiles/), including attribution, application identification, caching, and no bulk/offline prefetch.
- Emulator map rendering has been verified with standard OSM tiles. Address search is a separate FastAPI integration and may call Geoapify only when its backend key is configured; live address search was not part of the emulator map-flow verification.
- Android currently declares internet and fine/coarse location permissions and allows cleartext HTTP for local development. Do not treat this as production security configuration.

## Map review and Stage 3 integration (historical Google Maps implementation)

The following section records the reviewed Stage 3 Google Maps implementation at that milestone. Its active picker was later replaced to remove the API-key crash; see “No-key OSM entrance picker migration” below.

- **Stage 2 geometry review:** the KML loader interprets tuples as longitude,latitude[,altitude], then Google Maps receives latitude,longitude. The KML has one closed polygon boundary (38 tuples), 24 point records, and four complete routes with 518/585/709/869 vertices. Focused tests confirm the outside point and route endpoint remain present; geometry is not clipped.
- **Picker behavior:** Normal, Satellite, and Hybrid map types are retained. Map tap/long-press and dragging the red entrance marker update the selected `latlong2.LatLng`; confirmation returns that type. GPS recentering reports measured accuracy. FastAPI address search uses `/api/v1/geocoding/search` and expects `results` with `formatted`, `lat`, and `lon`, matching the inspected backend response shape. No backend API was changed.
- **Controller lifecycle:** Stage 2 review found redundant parent disposal. Stage 3 removed `_mapController?.dispose()` from the picker; the GoogleMap widget owns its controller lifecycle. Search timer and controller are still disposed by the screen.
- **North Reset:** retain it. The SDK compass is enabled, and the explicit action resets both bearing and tilt to zero, providing an always-available top-down orientation reset.
- **iOS location permission:** Stage 3 added `NSLocationWhenInUseUsageDescription` to `mobile/ios/Runner/Info.plist` for the existing house-entrance location flow. No unrelated iOS keys were changed.
- **Registration integration:** `main.dart` now imports `house_map_screen.dart` as `google_map` and uses `google_map.HouseMapScreen` only for house entrance selection. The welcome screen, five registration fields, validation, GPS capture/accuracy, review, and confirmation UI remain in place. The map receives the confirmed location or existing GPS/fallback coordinate and returns the selected `latlong2.LatLng` to the form. The existing address search contract is unchanged.
- **Build compatibility facts:** Android configuration inspected during Stage 2 has min SDK 24, fine/coarse location permissions, Java/Kotlin target 17; iOS deployment target 15.0; the locked Google Maps plugin declares Android min SDK 24 and iOS minimum 14.0. Stage 3's Android debug build did not complete: Flutter selected Android Studio's JDK 25 and Gradle 9.3.1 / AGP 9.1.0, then Gradle failed before app compilation with `The settings are not yet available for build.` A direct wrapper call without Flutter's Java selection could not locate a Java runtime. No Android configuration was changed to work around this.
- **Credentials and live maps:** no API key or billing configuration was added. No app was launched and no Google Maps API/tile request was made. Live rendering and device-level GPS testing remain unverified and require explicit approval for any credentials, billing, or external map service requests.

## Stage 3 implementation results (2026-11-16; historical before OSM migration)

- **Files changed:** `mobile/lib/main.dart`, `mobile/lib/maps/house_map_screen.dart`, `mobile/ios/Runner/Info.plist`, `mobile/test/widget_test.dart`, and this `AGENTS.md` update. `pubspec.yaml`, `pubspec.lock`, backend APIs, map assets, `flutter_map`, and `latlong2` were not removed or modified by this integration.
- **Pre-edit backup:** `backups/2026-11-16-stage3-before-edit/` contains snapshots of the root memory file and all edited source/config/test files, along with the dependency and generated Flutter metadata that `flutter pub get` can update.
- **Generated build files:** Flutter refreshed generated `.dart_tool` metadata and the Android build attempt created local Gradle/build caches. These are tool outputs, not intentional application-source or service configuration changes.
- **Dependency resolution:** `flutter pub get` succeeded. It reported newer versions outside current constraints; no dependency upgrade was requested.
- **Focused tests:** KML loader test: 1 passed. Overlay tests: 3 passed. Registration/widget tests: 4 passed, covering welcome-to-registration, required-field/mobile validation, requiring an entrance, and map-route/coordinate-result handoff. The final handoff test simulates a returned `LatLng`; it does not claim to render a live map.
- **Analyzer:** `flutter analyze --no-pub` exits 1 because it reports two pre-existing info-level findings only: unnecessary repeated underscores in `mobile/lib/main.dart` and `mobile/lib/main_backup.dart`. It reports no errors or warnings; the old undefined-`MyApp` starter-test error is gone.
- **Android debug build:** attempted with `flutter build apk --debug --no-pub`; failed during Gradle initialization with `The settings are not yet available for build.` The failure occurred before app compilation; build success is unverified.
- **Map rendering limitation:** the test suite verifies KML parsing, overlay construction, map modes, and registration result flow. Google Maps rendering on a device/emulator remains unverified because no API key is configured and no live map request is authorized.

## Stage 4 implementation results (2026-11-16)

- **Location capture service:** added `mobile/lib/location/location_capture.dart`. It checks whether location services are enabled, requests permission when denied, handles permanent denial, requests a high-accuracy device reading with a 25-second limit, preserves latitude/longitude/accuracy/timestamp, validates coordinate ranges, and returns user-readable retry errors. GPS remains device-local; no coordinates are sent to a new service.
- **Accuracy bands:** `0–5 m` Excellent, `>5–10 m` Good, `>10–20 m` Moderate, and `>20 m` Poor. These are UI categories for device-reported horizontal accuracy, not guarantees. Poor readings remain labelled as candidates and can be retried; no averaging is performed.
- **Separate readings:** registration stores the initial/inside candidate and outside/entrance GPS reading independently. The map's current-location control also reports an entrance GPS reading back to registration. Review shows a nominal great-circle separation between the two GPS points, with a warning that it is point separation rather than an accuracy estimate.
- **Final entrance:** the existing map picker remains the manual/drag pin interface. Its returned `LatLng` and a confirmation timestamp are stored separately from both GPS readings. The registration review displays initial coordinates, accuracy and capture time; entrance GPS values when available; final citizen-confirmed entrance coordinates and timestamp; and states that citizen confirmation is not independent verification or proof of ownership.
- **Data boundary:** `HouseLocationCapture` exposes initial, entrance-GPS, confirmed-entrance, timestamp, and derived status fields in memory. There is no backend persistence or schema change; that remains Stage 5. Existing FastAPI address search and all KML/map overlays remain unchanged.
- **Files changed:** `mobile/lib/main.dart`, `mobile/lib/maps/house_map_screen.dart`, new `mobile/lib/location/location_capture.dart`, `mobile/test/widget_test.dart`, new `mobile/test/location_capture_test.dart`, and `AGENTS.md`. No `pubspec`, backend, Android manifest, iOS plist, API key, billing, or paid-service change was made.
- **Pre-edit backup:** `backups/2026-11-16-stage4-before-edit/` contains the previous `AGENTS.md`, `main.dart`, `house_map_screen.dart`, and `widget_test.dart`. The two newly created location files had no pre-existing versions to back up.
- **Tests:** 19 tests passed across the KML loader (1), map overlays (3), location service/model (10), and registration widgets (5). Coverage includes accuracy boundaries, denied and permanently denied permission, disabled services, failed/invalid readings, timestamp/accuracy preservation, distinct GPS readings, poor-accuracy retry, final entrance result and review data consistency.
- **Analyzer:** `flutter analyze --no-pub` exits 1 on the same two pre-existing info-level underscore findings in `main.dart` and `main_backup.dart`. No new analyzer findings were introduced.
- **Field/build limitations at the Stage 4 milestone:** no physical device or outdoor/indoor GPS field test was performed, so physical accuracy and permission dialogs are unverified. No Google Maps API key/billing was configured and no live map request was made. The Android Gradle initialization failure was still unresolved at that point, and no Android build was repeated for Stage 4; it was later diagnosed and verified in the section below. The registration flow remains in-memory and reports that backend registration will be connected later.

## Android Gradle diagnosis and build verification (2026-11-16)

- **Root cause:** the earlier `The settings are not yet available for build.` was a secondary Gradle settings-initialization error. The underlying failure was that the Flutter settings plugin adds the Android `:jni` project from `/Users/admin/.pub-cache/hosted/pub.dev/jni-1.1.2/android`, and Gradle could not validate that directory as accessible/writable under the restricted Codex filesystem permissions. The directory exists. After granting this build session access to the existing pub cache and running `flutter pub get`, the build proceeded without changing project build configuration. Two idle Gradle daemons were then stopped; normal Gradle invocations succeeded afterward.
- **Toolchain review:** local Flutter 3.47.9 dependency checks require at least Gradle 8.14, Java 17, AGP 8.11.1, and KGP 2.2.20. The configured Gradle 9.3.1, JDK 25.0.4, AGP 9.1.0, and Kotlin plugin 2.4.0 are within the applicable published ranges: [Gradle Java runtime compatibility](https://docs.gradle.org/current/userguide/compatibility.html), [AGP required Gradle versions](https://developer.android.com/build/releases/about-agp), and [Kotlin Gradle compatibility](https://kotlinlang.org/docs/gradle-configure-project.html). Java restricted-method warnings were not the build root cause.
- **Files changed:** only this `AGENTS.md` project-memory file. No application, Android Gradle, dependency, or API configuration file was changed. `flutter pub get` left `pubspec.lock`, `.flutter-plugins-dependencies`, and backed-up `.dart_tool` metadata byte-identical.
- **Backups:** before running `flutter pub get` and editing this memory file, snapshots were made under `backups/2026-11-16-gradle-repair-before-edit/`: `AGENTS.md`, `pubspec.lock`, `.flutter-plugins-dependencies`, and `mobile/.dart_tool/{package_config.json,package_graph.json,version,flutter_build/dart_plugin_registrant.dart,dartpad/web_plugin_registrant.dart}`.
- **Commands/results:** `flutter doctor -v` exited 0; Android SDK/API 37, accepted licenses, and emulator `emulator-5554` were detected. `flutter pub get` exited 0 without dependency upgrades. `./gradlew help --no-configuration-cache --stacktrace` exited 0. `./gradlew assembleDebug --no-configuration-cache --stacktrace` exited 0 and produced `mobile/build/app/outputs/flutter-apk/app-debug.apk`. `flutter analyze` exited 1 with only the same two pre-existing infos (`unnecessary_underscores` in `lib/main.dart:1079` and `lib/main_backup.dart:938`). `flutter test` passed all 19 tests. `flutter run -d emulator-5554 --no-pub` built, installed, and launched the app on the Android 17 emulator.
- **Remaining warnings/limits:** Gradle logged an FSEvents watcher startup warning for the Flutter SDK and AGP 9 deprecation warnings for the existing `android.builtInKotlin=false`, `android.newDsl=false`, and Kotlin Android plugin configuration. Kotlin daemon temporary-file access was denied in this restricted session, but Gradle used its fallback compiler and the APK build succeeded. Flutter analytics was suppressed for Flutter commands so no telemetry file needed access. `flutter doctor` also reported incomplete Xcode/CocoaPods and missing Chrome; these do not affect Android. No Google Maps API key/billing was configured, and the map screen was not opened, so live map rendering remains unverified. No physical GPS field test was performed.
- **Stage status:** Stages 1–3 remain complete. Stage 4 client implementation and automated tests remain complete, with real-device GPS field validation pending. Stage 5 remains pending and was not started.

## No-key OSM entrance picker migration (2026-11-16)

- **Confirmed root cause:** Android logcat identified `PlatformException: java.lang.IllegalStateException: API key not found` when `google_maps_flutter` constructed its native Android `MapView`. The citizen entrance flow therefore depended on a Google Maps key even though the project requires a zero-budget path.
- **Fix:** the active `HouseMapScreen` is now implemented with the existing `flutter_map` package and standard OSM raster tiles at the official URL `https://tile.openstreetmap.org/{z}/{x}/{y}.png`. It sends the stable app identifier `com.geopostai.geopost_ai` as its user-agent package name and displays visible OSM attribution. There is no Google `GoogleMap` widget or native Google map view in `mobile/lib` or `mobile/test`; Android's generated plugin registrant still includes the retained Google Maps package, but registration no longer creates its native map view. No Maps API key, billing, paid service, backend, database, Android manifest, dependency, or asset was added/changed.
- **Preserved behavior:** `main.dart` routes Final Entrance Location to the OSM picker while retaining the Stage 4 initial and entrance GPS records independently, final citizen-confirmed `LatLng` and timestamp, existing registration fields/validation/review, and the `onLocationCaptured` callback for entrance GPS. The picker preserves the FastAPI address-search contract, GPS control, tap/long-press placement, move-pin mode with coordinate updates, confirmation/return, zoom controls, north reset, coordinate copy, pilot point list, and KML overlays. The loader renders the full polygon, all 24 source point records, all four untrimmed routes, including the outside point/route geometry. Normal map tiles are available; no satellite or hybrid control is offered because no verified zero-cost and legally usable source is configured. Existing `flutter_map`, `latlong2`, Google plugin dependency, Sentinel image, and KML asset remain.
- **Files changed:** `mobile/lib/maps/house_map_screen.dart`, `mobile/lib/main.dart`, `mobile/test/house_map_overlays_test.dart`, `mobile/test/widget_test.dart`, new `mobile/test/house_map_screen_test.dart`, and this `AGENTS.md`. No backend or database files changed. The new widget test did not have a pre-existing file to back up.
- **Backups:** pre-edit snapshots are in `backups/2026-11-16-osm-entrance-migration-before-edit/`, including the prior `AGENTS.md`, `main.dart`, map screen, existing tests, `pubspec.yaml`, `pubspec.lock`, `.flutter-plugins-dependencies`, and `.dart_tool` metadata. The `AGENTS.md` copy was verified identical to the pre-edit version before this memory update. `flutter pub get` left `pubspec.yaml` and `pubspec.lock` identical to their backups.
- **Generated outputs:** Flutter refreshed build/cache metadata under `mobile/.dart_tool/` and produced `mobile/build/app/outputs/flutter-apk/app-debug.apk`; these are generated tool outputs, not intentional source/config changes. `mobile/.flutter-plugins-dependencies` remained identical to its backup.
- **Verification:** `flutter pub get` succeeded. `flutter test` passed all 20 tests, including KML loader/overlay coverage, GPS/registration coverage, and a widget test for OSM map rendering, manual selection, pin dragging, and returning the entrance coordinate. `flutter analyze` exits 1 with only the two pre-existing info-level `unnecessary_underscores` findings in `lib/main.dart:1079` and `lib/main_backup.dart:938`; it reports no errors or warnings. `flutter build apk --debug` succeeded and produced `mobile/build/app/outputs/flutter-apk/app-debug.apk`. `flutter run -d emulator-5554 --no-pub` installed and launched the app; the final APK was reinstalled and launched on `emulator-5554` after narrowing the `main.dart` change to the import prefix and route reference. On emulator `emulator-5554`, the manual sequence Registration → Final Entrance Location → map opens → tap map → enable Move entrance pin → drag pin → confirm returned to registration with the changed coordinate. The app remained alive; AndroidRuntime logcat contained no `FATAL EXCEPTION`, `PlatformException`, or `API key not found` entry. No Google API key or billing was configured.
- **Warnings/limitations:** `flutter analyze` exits nonzero for the two existing info findings. Gradle emitted the existing restricted-Java-access and FSEvents notices; Kotlin daemon temp-file creation was denied in the restricted environment but Gradle fallback compilation succeeded. The emulator test validates map selection and registration return, not physical GPS accuracy or real indoor/outdoor behavior. Live FastAPI/Geoapify address search was not tested. OSM public tile availability is best-effort and subject to policy; it is not a production SLA, and bulk/offline tile prefetch is prohibited. Requests for visible map tiles disclose the viewport tile area/zoom to OSM's tile server; tile requests do not include resident fields or a separate registration payload. No satellite/hybrid imagery is available in this zero-budget implementation. The static Sentinel image remains unused in the active picker.
- **Stage status:** this no-key map migration is complete and emulator-verified. Stages 1–3 history and Stage 4 client implementation remain complete; physical GPS field validation is pending. Stage 5 remains pending and was not started.

## UI build Step 1 — Theme (2026-11-18)

Source: `docs/design/BUILD_PROMPT.md` (8 build steps; stop and report after each). Only Step 1 is done.

- **Added:** `mobile/lib/theme/geopost_tokens.dart` (colours, radii 28/20/16, 56 px pill, 44 px target), `geopost_text.dart` (Newsreader/Inter type scale), `geopost_theme.dart` (`GeoTheme.light()`), `mobile/lib/widgets/geopost_widgets.dart` (`PrimaryPillButton`, `OutlinePillButton`, `VerifiedChip`, `LockNote`, `WordmarkDot`, `GeoBackButton`, `ScreenScaffold`), `mobile/test/theme_widgets_test.dart` (12 tests), and `mobile/assets/fonts/{inter,newsreader}/` (Google Fonts variable TTFs + OFL 1.1 licence, downloaded once from github.com/google/fonts; no runtime network fetch).
- **Changed:** `pubspec.yaml` (font declarations only, no packages added; `pubspec.lock` unchanged); `main.dart` (theme argument → `GeoTheme.light()` plus import; no logic change). Backups: `backups/2026-11-18-step1-theme-before-edit/`.
- **Design fixes applied in Step 1:** placeholder colour #6B675F; `VerifiedChip` label/tooltip states "reviewed by the pilot team, does not prove ownership". Fix 1 (house-match wording) belongs to Step 7.
- **Results:** `flutter test` 32/32 PASS (20 existing + 12 new). `flutter analyze`: only the 2 pre-existing `unnecessary_underscores` infos. Debug APK built and launched on `Pixel_7` emulator; Inter renders. Existing screens keep hard-coded blue colours until rebuilt in Steps 3–5.
- **Tap targets (decided 2026-11-18):** 48 px minimum everywhere (`GeoSizes.minTouchTarget = 48`), replacing the design's 44 px. Updated in `docs/design/README.md` and `Spec.dc.html`; individual screen mock-ups and `BUILD_PROMPT.md` still show 44 px and are superseded by the README note. Tests use `androidTapTargetGuideline` (48 px).
- **NOT TESTED:** Newsreader rendering on device (no current screen uses it yet); real phone; iOS.

## UI build Step 2 — Navigation (2026-11-18)

- **Package added:** `go_router ^18.1.4` (Flutter team, BSD, free) for declarative routes, tab stacks and deep links. Transitive additions: `cupertino_ui`, `material_ui`, `flutter_localizations` (SDK).
- **Added:** `mobile/lib/app/routes.dart` (paths + `appScreens`: 29 app screens with design name, step and design links), `router.dart` (`createRouter`), `app_shell.dart` (Home / My ID / Household / Settings tabs via `StatefulShellRoute.indexedStack`, per-tab stacks; not-found screen), `placeholder_screen.dart` (placeholder per unbuilt screen + debug-only `/dev/screens` index), `mobile/test/router_test.dart` (42 tests).
- **Changed:** `main.dart` — `GeoPostApp` now `MaterialApp.router` (router created per app instance); Get Started uses `context.push('/register/address')`. `pubspec.yaml`/`pubspec.lock` (go_router). Backups: `backups/2026-11-18-step2-nav-before-edit/`.
- **Preserved:** `/` is still the existing `WelcomeScreen`; `/register/address` is the existing `RegistrationScreen` with GPS capture and the OSM map picker (opened with `Navigator.push`, returns `LatLng`) until Steps 3 and 5. All other routes are placeholders. Route parameters are opaque demo IDs only.
- **Pending:** Admin and AdminAudit (Step 8, separate web entry). Spec.dc.html is a style sheet, not a route.
- **Results:** `flutter test` 74/74 PASS (32 previous + 42 new). `flutter analyze`: only the 2 pre-existing `unnecessary_underscores` infos (`main.dart:1089`, `main_backup.dart:938`).
- **NOT TESTED:** Step 2 on the emulator or a real phone; Android back-button behaviour on device; deep links from outside the app.

## UI build Step 3 — Welcome, Login, Otp (2026-11-18)

- **Added:** `mobile/lib/screens/start/{welcome,login,otp}_screen.dart` from the `.dc.html` designs; `mobile/lib/data/auth_repository.dart` (`AuthRepository` interface, mobile validation/masking); `mobile/lib/data/demo_data.dart` (the single demo-data file; `DemoAuthRepository`, in memory only); `mobile/test/start_screens_test.dart` (22 tests). No packages added.
- **Demo sign-in (no backend):** accepts any valid Indian mobile, any password, any 6 digits; sends no SMS; stores and logs nothing. Login and Otp show a visible "DEMO SIGN-IN" notice. Forgot password / Resend say "not available in the demo". Full number never appears in a route; Otp shows `+91 98•••• 4521`. No route guards yet (Stage 6).
- **Changed:** `main.dart` (old blue `WelcomeScreen` class removed; registration/GPS/map code unchanged); `router.dart` (Welcome/Login/Otp wired, per-app demo auth); `geopost_widgets.dart` (`ScreenScaffold.fillViewport`, `DemoNotice`); `widget_test.dart` and `router_test.dart` (tap "Register your home" instead of "Get Started"; registration assertions unchanged). Backups: `backups/2026-11-18-step3-start-before-edit/`.
- **Navigation:** Welcome → Register your home → `/register/address` (existing registration + GPS + OSM map); Welcome → Log in → Login; password log in → `/id`; one-time code → Otp → `/home` (as in the design). Design-file quirk: Login's "Register your home" link pointed to Login; it now opens registration.
- **Results:** `flutter test` 96/96 PASS (74 previous + 22 new). `flutter analyze`: only the 2 pre-existing `unnecessary_underscores` infos (`main.dart:990`, `main_backup.dart:938`). Emulator (Pixel_7): Welcome and Login render with Newsreader/Inter and match the design; Welcome fits without scrolling. Widget tests use Flutter's block test font (wider than real fonts), so in-test layout positions are not representative.
- **Fixed during build:** the hidden OTP input was excluded from the accessibility tree by `Opacity(0)`; now `alwaysIncludeSemantics: true`.
- **NOT TESTED:** Otp screen on the emulator; keyboard/SMS-code autofill on a device; TalkBack; real phone; iOS.

## UI build Step 4 — Home, House ID, Share, Navigate, Photo, Notifications (2026-11-18)

- **Branch:** `step-4-home-id` (not pushed). Backups: `backups/2026-11-18-step4-home-before-edit/`.
- **Package added:** `qr_flutter ^4.1.0` (BSD-3; brings `qr 3.0.3`), draws the QR offline.
- **Added:** `mobile/lib/screens/home/{home,house_id,share,navigate,photo,notifications}_screen.dart`, `home_widgets.dart`; `mobile/lib/data/house_repository.dart` (`HouseRepository`, models, `LandmarkRules`); `mobile/lib/maps/osm_tiles.dart` (same tile URL/app ID as the picker; picker unchanged); `mobile/test/home_screens_test.dart` (40 tests).
- **Demo data:** all in `demo_data.dart` (`DemoHouseRepository`, in memory). QR payload is an opaque random token `gpt1_demo_…` only — no ID, name, address or coordinates (tested). Demo entrance = rounded vertex-average centre of the pilot polygon (11.1477, 76.0447), not a KML point record; used only to place the Navigate pin, never shown as text (tested on all six routes). Share never creates a link; Start navigation and Take a photo say they are not connected (visible demo notices).
- **Navigate:** OSM tiles, visible "© OpenStreetMap contributors", pilot boundary from the KML, zoom 15–18, no rotation, no prefetch. Entrance labelled "Entrance confirmed by the resident" (never as GPS).
- **Design deviations:** Notifications unread dots are ink, not coral (coral-twice rule); a 48 px notifications bell was added on Home (no entry point in the design); House ID "More options" opens Photo and landmarks / Copy House ID; House ID has no Back (it is a tab root).
- **Fixes to earlier steps:** `withWeight()` helper — `copyWith(fontWeight:)` did not change the rendered variable-font weight (Login "Register your home", OTP digits, +91, wordmark suffix were affected); `ScreenScaffold` header gave the wordmark only half the free space (overflow with two trailing buttons).
- **Results:** `flutter test` 140/140 PASS. `flutter analyze`: only the 2 pre-existing `unnecessary_underscores` infos. Emulator (Pixel_7): Home, House ID, Share, Navigate render with Newsreader/Inter; OSM tiles load; no crash. On this screen size the House ID Navigate button and Share's Create button need a scroll.
- **NOT TESTED:** Photo and Notifications on the emulator; QR scanning with a real scanner; TalkBack; real phone; iOS.

## BUILD_FULL_APP Part A — map and GPS fixes (2026-11-18, branch `full-structure`)

- **Owner decision applied:** the pilot KML is optional. The picker no longer gates the map on loading it, does not load it by default and does not fit the camera to it; a "Show pilot area" toggle loads it on demand and shows a message if it fails. Navigate no longer loads it. `kml_pilot_loader.dart`, `KmlFlutterMapOverlays` and `assets/images/maps/my area.kml` are kept (reversible).
- **Map evidence (before fix):** User-Agent `flutter_map (com.geopostai.geopost_ai)` OK (live HTTP 200); INTERNET in `src/main` manifest OK; tile errors silently swallowed; map built only after the KML future completed (spinner or error text, no map); camera fitted to KML bounds plus a fallback pin at 10.8505, 76.2711 (~35 km away). Which of these the S23 hit is unknown (no phone logcat).
- **Map fixes:** map renders immediately on the pin at zoom 17; zoom 8–19 picker / 15–18 Navigate; `errorTileCallback` → visible "Map tiles could not load…" banner with Retry (pin stays usable); failed tiles retried; fallback start = pilot-area centre (11.1477, 76.0447) via `OsmTiles.pilotAreaCentre`.
- **GPS fixes:** capture listens to the position stream up to 15 s, keeps the lowest-radius reading, stops at ≤10 m; TimeoutException message kept; Android "approximate only" permission detected with instructions; results labelled "±x m · band · captured HH:MM:SS"; Poor (>20 m) shows "Retry for better accuracy (over 20 m)"; "Resident-confirmed" replaces "Citizen-confirmed"; picker labels pin source (GPS reading vs placed by hand) and never shows GPS accuracy as the accuracy of a hand-placed pin.
- **Results:** `flutter test` 153/153 PASS; `flutter analyze` only the 2 pre-existing infos. Emulator: picker shows tiles immediately; offline banner shown with network off. **NOT TESTED on the S23** (owner reruns the sheet).

## BUILD_FULL_APP Part B — resident flow and registration per FLOW.md (2026-11-19)

- **Owner decisions applied:** FLOW.md wins over screen files and BUILD_FULL_APP. Coordinates are never shown in the UI (Part A follow-up `ccb611b` removed lat/long and Copy coordinates from the picker and legacy registration). Registration order: GPS -> entrance pin -> house details -> review -> House ID -> household. One consent checkbox (newest FLOW section), withdrawable later in Settings (Part C).
- **Flow built:** Welcome ("3 steps", EN | മലയാളം switch, both buttons -> Login) -> Login/Otp -> Consent -> HomeNew (`/start`, no tabs; avatar -> `/account`) -> RegGps (1/4, inside + entrance readings, Poor retry, blocked -> GpsDenied) -> RegPin (2/4, fixed centre pin, search on submit/600 ms pause via existing backend search, centre-on-me, address chip, three values separate, "I placed it myself" required) -> RegAddress "About your house" (3/4, road/area/PIN pre-filled from the pin; empty when the map has no name; only house name required) -> RegReview (4/4, inside reading, entrance GPS reading and resident-confirmed pin as separate rows; Edit returns to review) -> RegDone (pending verification) -> tabs. Router redirects tab routes to HomeNew until registered.
- **Data:** `AppSession` (consent, registered, language), `RegistrationRepository` + `DemoRegistrationRepository` (demo House ID and opaque token, in memory), `ReverseGeocoder`/`AddressSearch` interfaces. `BackendReverseGeocoder` calls `/api/v1/geocoding/reverse`, which is NOT implemented in the backend yet, so pre-fill is currently always empty on devices (resident types the address). Home/ID cards show "Pending verification" until the pilot team reviews.
- **Design-file mismatches (FLOW.md applied instead):** RegAddress file still says "STEP 1 OF 4 · Where is your house?"; RegGps back link points to the address screen; HomeNew and Welcome step lists use the old order.
- **Malayalam:** only Welcome strings are translated, as a DRAFT needing native-speaker review; other screens stay English.
- **Legacy:** the old single-form `RegistrationScreen` and `HouseMapScreen` picker remain in code and tests but are no longer routed.
- **Results:** `flutter test` 178/178 PASS; `flutter analyze` only the 2 pre-existing infos. Emulator: RegPin renders with tiles, fixed pin, chip. **S23 map check NOT DONE** (phone not visible to adb this session).

## BUILD_FULL_APP Part B2 and C (2026-11-19, branch `full-structure`)

- **B2 (`d329a74`):** Welcome final wording (mark your gate / place the pin / add house details), white step cards, 3 pictures changing every 3 s with 48 px dots; auto-change stops on a dot tap or when reduce-motion is on; Malayalam pre-selected when the phone locale is `ml`.
- **C:** `HouseholdRepository` (members, access log, wrong-location reports) + `DemoHouseholdRepository` (full demo for an already-registered session; "Only you so far" after registering in-session). Screens: Household (with HouseholdEmpty state), Member (remove with confirmation; owner cannot be removed), AddMember (name, +91 mobile stored masked only, relation, access level, consent tick; demo: no SMS), Access activity (revoke links; lists "Navigation started" entries for Part D), Settings (account rows demo, Language, entrance alerts, **Delivery partner access** = withdraw/restore the single consent, Access activity, download/delete demo, log out) at `/settings` (tabs) and `/account` (no tabs), Language (EN / മലയാളം, Save), Report a wrong location (from ID card More options; pilot team only, demo in memory).
- **Bug fixed during C:** the router refreshed on every session change, so saving a language raced with closing the screen; the router now listens only to `AppSession.routeRefresh` (registered / sign-out).
- **Results:** `flutter test` 205/205 PASS; `flutter analyze` only the 2 pre-existing infos. **NOT TESTED on the S23.**

## BUILD_FULL_APP Part D — delivery partner app (2026-11-19)

- **Package added:** `url_launcher ^6.3.3` (Flutter team, BSD) — opens the phone's maps app for "Start navigation". No paid SDK, no in-app turn-by-turn.
- **Matcher:** `lib/delivery/matcher.dart`, pure Dart, text only, per the build guide: clean text (short forms, "RoseCottage" = "Rose Cottage"), candidates = assigned jobs then same-PIN houses inside the pilot, trigram similarity (pg_trgm-like), weights name 40 / road 20 / PIN 15 / area 10 / recipient 15, bands >=80 strong, 55-79 possible, <55 none; unassigned houses are only counted, never returned or named. Unit tests in `test/matcher_test.dart`. Weights still need tuning on >= 50 real labels (guide).
- **Screens:** DeliveryList (jobs, scan card, House ID lookup that only opens assigned houses and does not reveal others), ScanLabel (camera + text reading are labelled placeholders: ML Kit has no Malayalam, Tesseract to be tested; "Take photo" uses a demo label), LabelRead, LabelMatch (locked houses shown only as "A similar house, not on your list"; human confirms "Yes, this is the house"), NoMatch, DeliveryHouse (OSM map with demo partner position and entrance pin, rounded distance and ETA, VerifiedChip/PendingChip), Proof (code / photo placeholder / neighbour), DeliveryFailed, History (names and times only), Offline (`/delivery/offline`; demo `online` flag — real connectivity detection is pending).
- **Navigation hand-off:** shown only for an assigned, open job whose resident consented (demo: Kunnath Villa has not; Rose Cottage also follows this device's Settings toggle while its resident is signed in). Tries `google.navigation:` (Android), then `geo:`, then a Google Maps directions URL (driving). Coordinates appear only in those URIs — never on screen or in logs. Each successful hand-off writes "Navigation started" to the access log shown in the resident's Access activity. No maps app -> stays on the in-app map.
- **Results:** `flutter test` 250/250 PASS; `flutter analyze` only the 2 pre-existing infos. **NOT TESTED on a phone:** maps-app hand-off, camera, offline detection.

## BUILD_FULL_APP Part E — admin (2026-11-19)

- `AdminRepository` + `DemoAdminRepository`; `AdminQueueScreen` (`/admin`) and `AdminAuditScreen` (`/admin/audit`), responsive (side nav >= 900 px, stacked below), clearly marked "ADMIN · PILOT TEAM · DEMO (no reviewer sign-in yet)". Approve is worded "Approve as reviewed" with "does not prove property ownership"; Ask to retake; both write audit entries. Audit log filters (all / entrance views / admin actions / changes); no coordinates anywhere (pin-vs-GPS shown as rounded metres).
- Not linked from the resident or delivery screens (pilot-team web later); reachable by route and the debug screen index.

## S23 feedback fixes (2026-11-19, branch `full-structure`)

- **Search cause (from code; S23 logs not available):** the app called `http://10.0.2.2:8000` (emulator-only alias for the Mac), so on a real phone it could not connect; no backend was running; the error was swallowed. **Fix (`5d4679a`):** `NominatimClient` (OSM Nominatim over HTTPS, app User-Agent, max 1 request/s shared with the road lookup, in-memory cache, typed failures, no key). Search on submit only (Nominatim policy forbids search-as-you-type). Messages: "No result found" / "Search failed. Move the map instead." Debug logs show only the error type. Live check: "OLAMATHIL" returns 3 results. `geocoding_backend.dart` is kept but no longer used by the router.
- **No road on the map (`76192b4`):** road lookup now via Nominatim; at the pilot centre OSM has no road/village (chip "Road name not on the map here"); registration completes with only a house name. Nominatim returned PIN 676500 at the pilot centre (design says 676121) — pre-filled PINs must be checked.
- **Satellite (`06ffdb2`):** Esri terms checked first: free ArcGIS Location Platform tier without a card (~2M tiles per billing cycle, then usage stops; account stays active with use in the last 12 months); commercial-use terms not fully clear publicly. Owner chose key-optional. Toggle on RegPin only when `ESRI_API_KEY` is given at build time (`flutter run --dart-define-from-file=.env`, `mobile/.env` gitignored); key sent in `X-Esri-Authorization` header, never in URLs/code/logs; Esri credit shown. OSM stays default. No Google Maps.
- **Household:** already built in Part C (`86a6423`); the S23 was running an older build.
- **NOT TESTED on the S23:** all of the above.

## Map accuracy round (2026-11-19, branch `full-structure`)

- **Search message on the S23:** "Search is not available right now" exists only in builds between `57faf69` and `5d4679a`; the phone runs an old build. Cause (from code; phone logs unavailable): emulator-only URL `10.0.2.2`. Current code uses Nominatim with "No result found" / "Search failed. Move the map instead."
- **Welcome (`c1169b0`):** pictures change every 3 s, no dots, no tap; stop only under reduce-motion.
- **Google Maps option (`377491d`), owner decision "picker only, store resident data":** `GooglePinScreen` (google_maps_flutter; fixed centre pin; my-location; Satellite = hybrid; Places Autocomplete (New) with session tokens, 400 ms debounce; Place Details location-only to move the camera, never stored; Geocoding once per camera stop for the chip). `EntrancePinScreen` uses Google only when `GOOGLE_MAPS_API_KEY` is in `mobile/.env` (Gradle -> manifest placeholder; Dart via `--dart-define-from-file=.env`); otherwise, or when Google rejects the key, the OSM picker with Nominatim. Navigate/delivery stay OSM. Debug APK builds with no key; emulator shows OSM picker without crash.
- **Google terms read (ToS + Service Specific Terms):** Places lat/lng cache max 30 days (§14.3); Geocoding lat/lng/address may be kept only for the app's own end-user feature (§6.3.2); place IDs storable; no Google content on/near a non-Google map (ToS 3.2.3(e)); no creating content from Google Maps Content (3.2.3(c)). Store only the resident-confirmed camera centre and resident-confirmed text. **Legal review needed before the pilot** (registry built on Google imagery; Google-picked pins shown later on OSM screens).
- **APIs to enable:** Maps SDK for Android, Places API (New), Geocoding API (Maps SDK for iOS only if iOS is built).
- **NOT TESTED on the S23:** all of the above.

## Google Maps code, built but switched off (2026-11-19, `8efa28c`)

- **Status update (same day):** no Google key and no billing, so OSM + Nominatim is the main map today. The code below is kept exactly as built (key-optional) and turns on only if a key is added to `mobile/.env`.

- Task: `docs/tasks/GOOGLE_MAPS_MAIN.md`. `MapProvider` + `MapProviderSwitch` (`lib/maps/map_provider.dart`) decide Google vs OSM once per session; a rejected key on any screen switches the whole app to OSM with one message. RegPin (Google picker default), Navigate (Google map + entrance marker) and Delivery house (Google map + partner and entrance markers; distance/ETA unchanged) all use it. `lib/maps/google_map_views.dart` holds the shared Google marker map and `MapMover`.
- **Session key check:** Google's Maps SDK gives no "key rejected" signal (it shows a blank map), so the first Google map screen per session runs ONE Geocoding request for the pilot-area centre (public point, never a house; key and URL never logged; ~1 billed Geocoding request per session). It proves only the Geocoding API; the same key must also have Maps SDK for Android and Places API (New) enabled.
- Demo house entrance moved off the pilot centre (fictional point; still 850 m / 4 min in the delivery demo) so the check never coincides with a house.
- `house_map_screen.dart`: reached only by the legacy `RegistrationScreen`, which no route builds — not live; left unchanged.
- Navigate shows no distance: the screen has no current position (adding one would need a GPS request on that screen). Esri satellite code kept; only appears on the OSM picker.
- Tests: 296/296 PASS (Google with key, OSM without, fallback on rejection for RegPin, Navigate, Delivery house; no real network). **NOT TESTED on the S23.**

## Rounds r4–r5 (2026-11-19/20, branch `full-structure`, local commits, not pushed)

- **r4:** keyboard-safe entrance pin search, Navigate maps hand-off, camera via image_picker (owner-approved), owner edits on House ID, Profile details, multi-house flag, Home animation. See docs/HANDOFF.md.
- **r5:** delivery partner v2 (Today, Search, Scan, What we read, Best match with a 5-check matcher, Delivery house, Last 50 metres, Proof with required photo) and resident Photo and landmarks design B. No new packages. 409 tests pass.
- **Confirmed decisions (r5):** phone numbers are last 4 digits only everywhere; only parcels assigned to the partner today are listed/searched/matched; proof photo required; "Call resident" disabled until a backend exists; label reading stays a demo until the owner approves r6.
- **Photo metadata:** image_picker does not strip EXIF/GPS (verified in its Android source: ExifDataCopier copies GPS tags). The app strips metadata itself in `mobile/lib/photos/image_metadata.dart` (pure Dart; JPEG/PNG only; other types refused). Owner to confirm this approach.
- **Pre-commit check:** `mobile/tool/check.sh`.

## Round r6 — safe scan + autofill (2026-11-24, branch `full-structure`, local commits, not pushed)

- **Task:** `docs/tasks/R6_SAFE_SCAN_AUTOFILL.md` (owner decision 2026-11-23, "Safe and legal first"). Frontend only, demo data, no backend, no new packages, no OCR.
- **Built:** autofill hints on the resident's own forms (Login mobile in both modes, Otp code, Profile name, About your house road/area/PIN; map-filled fields get no hint so the map wins); every `AutofillGroup` uses `onDisposeAction: AutofillContextAction.cancel` (Flutter's default commit sends `finishAutofillContext(shouldSave: true)`). No autofill / suggestions / autocorrect / IME learning on Add member, Edit member, delivery Search and What we read (`MobileNumberField.privateEntry`). "Save this match?" sheet after Best match: Save match keeps only parcel, house and time (`SavedMatch`, in memory) and shows a "Label checked" chip on Today and Delivery house; Don't save keeps nothing. Read label text cleared on every exit from the scan flow (`DeliveryRepository.clearLabel`, also when the Scan screen is disposed). Scan line "Photo and label text are not kept. Only the match is saved."
- **Confirmed decisions (2026-11-23):** label photo never saved; label text not kept, used only to find the assigned parcel; only the match is saved and only on "Save match". The app never asks Android to save autofill data. Other people's data and every delivery-partner field: no autofill, no keyboard learning. Real label reading after backend B4 (ML Kit English first, Tesseract later for Malayalam).
- **Results:** `flutter test` 433/433 PASS; `flutter analyze` only the 2 pre-existing infos. **NOT TESTED on the S23.**
- Build label `full-structure · 2026-11-24 · r6`. `docs/tasks/B1_BACKEND_FOUNDATION.md` left untracked on purpose.

## Round r7 — owner feedback before the backend (2026-11-24, branch `full-structure`, local commits, not pushed)

- **Task:** `docs/tasks/R7_OWNER_FEEDBACK.md` (owner decisions 2026-11-24; the task wins over FLOW.md, FLOW.md updated). Frontend only, demo data, no new packages (fake HTTP via `package:http/testing.dart`, part of `http`).
- **Built:** one-time-code-only sign-in (Login: mobile + "Send code"; `signInWithPassword` removed); Welcome "Continue with mobile number" (owner addition); Photon typing suggestions on the entrance pin (`lib/maps/photon_client.dart`); About your house with four required fields, touched-only hints and an optional gate photo (shared `SessionPhotos`); Home "Gate photo & landmarks" row and "Add gate photo"; masked "Call resident" demo (`CallService`, `DemoCallService`, `AppSession.callsAllowed`, `DeliveryJob.residentAllowsCalls`, `AccessEventKind.callRequested`).
- **Confirmed decisions (2026-11-24):** no password login; delivery partners never see the resident's full number and the app never opens the dialer with it; real calls via a server-side masked-calling service later (provider and cost decided by the owner); public Photon for development and the small pilot only.
- **Results:** `flutter test` 465/465 PASS; `flutter analyze` only the 2 pre-existing infos. **NOT TESTED on the S23.**
- Build label `full-structure · 2026-11-24 · r7`. `docs/tasks/B1_BACKEND_FOUNDATION.md` left untracked on purpose.

## Development roadmap (Stages 1–10)

| Stage | Scope | Status |
|---|---|---|
| 1 | KML loader and geometry tests | Completed and user-reviewed |
| 2 | Separate Google Maps screen and overlays | Completed and reviewed as the original design; live Google rendering remains unverified; active picker later migrated to OSM |
| 3 | Integrate map picker into citizen registration | Originally integrated with Google Maps; registration now opens the OSM picker after the no-key migration |
| 4 | GPS accuracy, inside/outside-house capture, and entrance verification | Client implementation and automated tests complete; real-device field validation pending |
| 5 | PostgreSQL/PostGIS schema and Digital House ID | Pending |
| 6 | Secure backend, authentication, authorization, and privacy | Pending |
| 7 | Delivery-personnel app and authorized navigation | UI built with demo data (Part D): matcher, consent-gated maps hand-off, access log; camera/OCR placeholders; backend pending; NOT TESTED on a phone |
| 8 | Admin dashboard and management | Demo screens in the app under `/admin` (Part E); separate web build, reviewer sign-in and API pending |
| 9 | Real-world testing and pilot-area validation | Pending |
| 10 | Pilot deployment and production readiness | Pending |

Stages 1–3 are complete. Stage 4's client implementation and automated tests are complete, but physical GPS behavior has not been field-validated. Stage 5 remains pending and must not begin until the user approves the next stage.

## Progress

### Completed

- **Map Stage 1 — KML loader:** added the XML dependency/asset declaration, parser, and geometry test. The user reviewed and approved Stage 1.
- **Map Stage 2 — separate Google Maps screen:** added `house_map_screen.dart`, the Google Maps Flutter dependency, and focused overlay tests. The user kept `main.dart` unchanged during Stage 2; Stage 3 now integrates the screen into registration.
- **Map Stage 3 — registration integration:** complete as historical Google Maps integration. The active registration route was subsequently migrated to the existing OSM/flutter_map implementation; see the no-key migration section above.
- **Stage 4 — accurate location and entrance confirmation:** client implementation and automated tests are complete. Real-device inside/outside GPS field validation remains pending; do not claim physical accuracy has been validated.
- **Stage 2 final review:** controller lifecycle, GPS, coordinate conversion, full KML geometry, map modes, search response compatibility, registration interface, North Reset, and Android/iOS configuration were reviewed before Stage 3.

### Current status

- **2026-11-19 (branch `full-structure`, not pushed):** all designed screens exist and are reachable with demo data (36 routes incl. admin), following FLOW.md. Commits: Part A `388d380` + `ccb611b`, Part B `57faf69`, B2 `d329a74`, C `86a6423`, D `9800f7e`, E (this commit). `flutter test` 261/261 PASS; `flutter analyze` only the 2 pre-existing infos. Backend, database, real login/auth, real reverse geocoding, camera/OCR and connectivity detection are still pending. **Nothing in Parts A–E has been verified on the Samsung S23** (phone not visible to adb in this session); the owner's sheet tests stay NOT TESTED until rerun.
- Stages 1–3 and the Stage 4 client implementation/tests are complete. The active OSM picker now opens and its tap/drag/confirm flow was verified on `emulator-5554`; physical indoor/outdoor GPS field validation remains pending.
- Latest `flutter test` passed all 20 tests. `flutter build apk --debug` succeeded and `flutter run -d emulator-5554 --no-pub` installed and launched the app. `flutter analyze` reports only two pre-existing informational findings (`unnecessary_underscores` in `main.dart` and `main_backup.dart`), with no errors or warnings.
- The no-key OSM migration means no Google Maps key is needed for the active map. `google_maps_flutter` is still retained as a dependency and Android plugin registration; no `GoogleMap` widget is instantiated by app/test source.
- `NSLocationWhenInUseUsageDescription` has been added to iOS `Info.plist`; native iOS build/device permission behavior is not verified.
- The larger startup roadmap (market, legal, business, pilot validation, production backend/database, and enterprise products) is not yet complete.

### Pending

- Owner reruns the phone test sheet on the S23 (map tiles, GPS best-of-stream capture, registration flow, maps hand-off).
- **Photon (r7, typing suggestions on the entrance pin):** the public Photon server `https://photon.komoot.io/api` is for development and the small pilot only (fair use, may be throttled, no availability guarantee). Later we self-host Photon with the backend. Nominatim stays for the Search key and the road chip.
- Backend `/api/v1/geocoding/reverse` (e.g. OSM Nominatim, 1 req/s, cached) so RegAddress can pre-fill road/area/PIN; until then fields arrive empty.
- Malayalam: only Welcome is translated (draft, needs native review).
- Matcher weights to tune on >= 50 real labels; on-device text reading (ML Kit Latin; Tesseract for Malayalam) after backend B4 (owner decision 2026-11-23).
- LATER (r7): self-host Photon with the backend; choose a masked-calling provider for "Call resident" (owner decides provider and cost).
- LATER (owner decision 2026-11-23, not in r6): suggest a resident's address from server data only for the resident's own OTP-verified number, never by name, address text only (the resident still places the pin), only after backend B3 and a DPDP legal check.
- Real-device inside/outside GPS and permission field testing for Stage 4.
- No Android Gradle project change was needed for the diagnosed permission issue. If a future build runs in a restricted environment, ensure the Flutter pub cache and required Flutter/Kotlin tool caches are accessible; keep analytics suppressed when telemetry-file access is restricted. Do not change the wrapper/AGP/JDK configuration without new evidence, review, and backups.
- Owner: delete the old Google API key in Google Cloud > Credentials (it was exposed in a browser tab). Google stays switched off (no key, no billing). If Google is ever turned on: one key with Maps SDK for Android, Places API (New) and Geocoding API, a budget alert, the key only in `mobile/.env`, and a legal review of Google's terms first. Any paid provider still needs explicit approval.
- Keep `flutter_map`, `latlong2`, Sentinel image assets, and `main_backup.dart` intact until a later approved cleanup after a successful replacement build.
- Continue the broader market, legal, business, pilot, production backend/database, and enterprise roadmap only as separately scoped work.

### Next recommended action

- **Connect the S23 and rerun the owner's test sheet on the `full-structure` build** (Part A map check first). Stage 5 (backend/database) remains pending and must not start without separate user approval.
