# GEOPOST AI: screen flow (final design decisions)

Source of truth for screen order. Screen files are in `screens/`, laid out in `canvas.json`.

## Decisions
- Register the home FIRST. Household, Share, Navigate and My ID exist only after the home is registered.
- Before registering there is NO bottom tab bar (screen HomeNew). Settings opens from the avatar at top right.
- After registering the bottom tabs are Home, My ID, Household, Settings.
- Language: chosen with the EN | Malayalam switch on Welcome (top right, one tap). No separate first-run language screen. Later changes in Settings > Language (screen Language). Pre-select the phone's language on first launch.
- Welcome is the "3 steps" version (mark your gate, place the pin, add house details). Both buttons go to Login.
- Consent comes after OTP and before the first Home.
- Household right after registering shows the empty state (HouseholdEmpty: "Only you so far").
- Tap targets 48 px minimum. Coordinates are never shown in the UI or put in the QR.
- Keyboard autofill (owner decision 2026-11-23, r6): the resident's OWN forms may offer the phone's autofill suggestions above the keyboard (Login mobile in both modes, Otp code, Profile name, About your house road / area / PIN; house name has no hint). Road, area and PIN get a hint only when the map left them empty, so the map's values win. The app never asks Android to SAVE autofill data (every AutofillGroup closes with "cancel", never finishAutofillContext(shouldSave: true)).
- Other people's data (owner decision 2026-11-23, r6): Add member, Edit member and every delivery-partner text field (Search box, What we read fields) offer no autofill, no suggestions, no autocorrect and no personalised keyboard learning, so the keyboard never learns customer names or phone numbers.
- LATER, not built: suggesting a resident's address from server data. Allowed only for the resident's own OTP-verified number, never by name, address text only (the resident still places the pin), only after backend B3 and a DPDP legal check.
- Map provider (owner decision 2026-11-19, updated): OSM + Nominatim is the main map on every map screen (entrance pin, Navigate, Delivery house). Google Maps is built but switched off (no key, no billing). It turns on only if a key is added to mobile/.env later; then the provider is decided once per app session, with OSM as the automatic fallback if Google rejects the key. One provider per screen; Google content is never drawn on an OSM map. Store only the point and address text the resident confirms, never Google's coordinates or place details.

## Resident (the resident only does two things: mark the house, then give the household details)
1. Welcome -> Login -> Otp -> Consent -> HomeNew (not registered)
2. HomeNew -> RegGps (GpsDenied if blocked) -> RegPin -> RegAddress (house details, road/area/PIN pre-filled from the pin) -> RegReview -> RegDone
3. RegDone -> HouseholdEmpty -> AddMember -> Household -> Member
4. Registered: Home, Main (House ID card), Photo (gate photo and landmarks, added later from the ID card), Share, Navigate, Activity, Notifications, Settings, Language, ReportWrong
- Add member: name required; mobile number optional ("Add it to send an invite link. Leave empty for children or elders without a phone."). With a mobile: button "Send invite", an invite is sent and only the masked number is kept ("Invite sent"). Without: button "Add member", the intro does not promise an invite, and the person is added straight away as a household member ("Member added").
- Relationship emoji (decoration only, not read by screen readers): Owner 🏠, Spouse 💑, Parent 🧓, Child 🧒, Tenant 🔑, Other 👤.
- One house per account in the pilot: Home does not show "Register another house" (hidden behind `kAllowMultipleHouses = false`; the code and the route `/register/gps?new=1` are kept).
- Owner edits (House ID > More options, owner only; members do not see them): "Edit house details" opens RegAddress in edit mode (pre-filled, "Save changes", no landmark field: landmarks are edited under Photo); "Move entrance pin" opens RegPin in edit mode at the current pin. Saving keeps the House ID and QR token and sets the status back to "Pending verification". Going back saves nothing.
- Settings > Profile details (screen Profile): the name can be edited (Home and Settings follow it); the mobile is shown masked and cannot be changed there. There is no "Change password" (sign-in is by mobile + OTP).
- Photos (gate and house photos on Photo, parcel photo on Proof): camera or gallery via image_picker. All metadata (EXIF, GPS, XMP, maker trailers) is removed in the app before a photo is kept (image_picker itself does not remove it); only JPEG and PNG can be cleaned, other types are refused. They stay on the phone in memory for this session only: no upload, no backend, never logged. Cancel or failure shows a short message.
- Photo and landmarks (r5, design B): dark "PREVIEW · LAST 50 METRES" (what an assigned delivery partner sees: gate photo large, house photo inset, landmark chips; live), "n of 3 done" (gate photo, house photo, landmarks). Gate photo = main photo, needed; house photo optional; each with "Take" (camera) and "Upload" (gallery). Tap-to-add landmark suggestions (tap again to remove) plus a type-your-own field. Note: "No people or number plates. Location data is removed from photos."
- Settings > Profile details: a new name also updates the owner's row in Household and Member detail ("Name (You)").
- Home "Your house" card: a small decorative picture of a house where the orange entrance pin drops onto the gate, then pulses gently about every 4 s. Not read by screen readers; still under "reduce motion".
- Member detail: no Email row. "Edit details" edits name, mobile (optional; empty keeps the current number), relationship and access; the owner cannot change their own relationship or access.

## Delivery partner (separate app mode)
- Entry: Welcome -> "Delivery partner? Sign in here" (small link under Log in) -> Login in partner mode ("Delivery partner sign in") -> Otp -> DeliveryList. Partners skip Consent and HomeNew (those are for residents) and see no "Register your home" link. Demo: any 6-digit code.
- The mode is remembered on the phone (one on/off flag, no personal data): the next app start opens DeliveryList until "Log out". Log out returns to Welcome and clears the mode.
- Flow (r5, owner design 19 Nov 2026): Today (DeliveryList) -> Scan (ScanLabel) -> What we read (LabelRead) -> Best match (LabelMatch, or NoMatch) -> Delivery house -> Start navigation (maps app) or "I've arrived" -> Last 50 metres -> "I'm at the gate" -> Proof -> back to Today. "Problem" / "Can't find it" -> DeliveryFailed. Today's search box -> Search -> Delivery house. History; Offline is the no-network state.
- Only parcels assigned to this partner today are listed, searched or matched. Houses not assigned are never shown or named. Phone numbers: last 4 digits only, everywhere.
- Today: "n of m done" + progress bar, 64 px "Scan parcel label", search box, filters To go / Done / Problems, cards nearest first (the nearest open parcel is "Next", highlighted). Status always as a word + icon (Next clay, Queued, Done green, Problem amber).
- Search: chips All / Name / Address / Phone / House ID, hint per chip. Names in English and Malayalam, road/area/landmark/PIN, House ID (spaces and dashes ignored), phone by last 4 digits only (longer input: short message, no search). Empty: "No parcels match" + "Scan the label instead". "Not in the list? Ask your hub to assign it."
- Scan: Auto-capture (on) and Many parcels toggles; NAME, HOUSE, AREA, PIN, PHONE boxes (Read / Check); "Type or search", shutter, "Scan House ID QR"; under the shutter: "Photo and label text are not kept. Only the match is saved." Label reading stays a DEMO stand-in (owner decision 2026-11-23: real reading, ML Kit for English first and Tesseract later for Malayalam, comes after backend B4). QR scanning is not built (opens Search by House ID).
- Label privacy (owner decision 2026-11-23, r6): the label PHOTO is never saved (not in the app, not in the gallery, not uploaded). The label TEXT (name, address, phone) is not kept either: it is used only to find the matching assigned parcel and is cleared from memory when the partner leaves the scan flow (Close camera or phone back to Today, Scan again / Back to camera, Save match, Don't save). Nothing from the label goes to shared_preferences, files or logs. Only the MATCH (which parcel, which house, time) is saved, and only if the partner taps "Save match".
- What we read: High / Check per field (Check = amber border), "Label says: …" for the original (e.g. Malayalam); every field (Name, House, Area, PIN, Phone) can be edited to fix reading mistakes; the phone is shown and matched by its last 4 digits only; "Find the house" / "Scan again".
- Best match: 5 checks per assigned, open parcel (Resident name, House name, PIN code, Phone last 4, Area or landmark), each Match / Close / No; score = matches; Strong >= 4, Maybe 2-3, else no match. Shows the bar, "Why this house", "Also possible" (next candidate + score), "Open this house" / "Not this house".
- Save this match? (r6): "Open this house" opens a bottom sheet: "<House name> · parcel for <recipient>", the checks that matched, the note "Only the match is saved. The label photo and the label text are not kept.", "Save match" (primary) / "Don't save". Both open Delivery house. "Save match" marks the parcel "Label checked" (word + icon chip on Today and Delivery house; demo, in memory); "Don't save" saves nothing. Dismissing the sheet stays on Best match.
- Delivery house: map with your position, a straight guide line and the entrance pin, "550 m · 3 min"; resident's entrance note, gate photo first then house photo, landmark chips; 64 px "Start navigation" (consent rule unchanged), "I've arrived", "Call resident" disabled ("Coming later": needs the backend, never dials), "Problem".
- Last 50 metres: black on white, very large text; arrow + distance + "Gate on your left" (demo values until live position exists), gate photo large (house photo small), two entrance-note lines; "I'm at the gate" / "Can't find it".
- Proof: photo of the parcel at the gate is REQUIRED (owner decision), then "Handed to" Resident (default) / Family member / Neighbour / Left at gate. Complete ends access to that entrance and moves the parcel to Done.

## Pilot team (web)
Admin (verification queue) -> AdminAudit

## Map and navigation
### In-app maps
- Provider: OSM + Nominatim (see Decisions; Google Maps is built but switched off).
- Entrance pin search (r4, S23 keyboard bug): while the keyboard is open (or the search field has focus) the bottom panel and the map buttons hide, so the search bar and the results list (max 5, scrolls) stay above the keyboard. Choosing a result or closing the keyboard closes it, moves the pin and map, and brings the panel back.
- Entrance pin (RegPin, OSM; changed in r3 after the S23 test): the pin is drawn ON the map at the selected point. Zoom (buttons and pinch) and panning never change the point; it changes ONLY when the resident holds and drags the pin (hint: "Hold and drag the pin to your gate."). It starts at the GPS reading; "Centre on my location" and choosing a search result move the pin (and the map) there. The address chip sits above the pin. The resident ticks "I placed it myself", then Confirm, which saves the pin's point (not the map centre) as the resident-confirmed entrance. Zoom to street level. Show three values separately: inside reading, entrance GPS reading, resident-confirmed entrance. (The switched-off Google picker still uses a fixed centre pin.)
- Search uses OSM Nominatim from the app (max 1 request per second, app User-Agent, search on submit only, as Nominatim's policy requires); the address chip uses a Nominatim reverse lookup after the map stops moving. Google Places Autocomplete (session tokens, debounce) and Google Geocoding are built but switched off; they are used only if a Google key is added to mobile/.env later. No backend and no emulator-only addresses in phone code paths.
- Navigate: in-app map with the entrance pin and a rounded distance (distance not built yet: it needs the resident's current position). "Start navigation" uses the same maps hand-off as the delivery partner (below); if no maps app opens: "No maps app found. Use the map here to reach the entrance."
- Delivery house: in-app map with the delivery partner position, a straight dashed guide line to the entrance pin (not a road route), distance and ETA.
- Coordinates are never shown in the UI, logs or QR. They are passed only to the phone's maps app.

### Start navigation (hand-off)
- "Start navigation in Maps" opens the phone's maps app with directions to the confirmed entrance (Android: google.navigation intent, then a geo: link, then a Google Maps directions URL in driving mode, via url_launcher). The app does NOT draw its own turn-by-turn route. If no maps app is available, stay on the in-app map.
- The button shows only on a parcel assigned to this delivery partner AND only if the resident ticked the consent checkbox. Otherwise show the map with "Show on map" only (no hand-off).
- Each hand-off writes an access-log entry ("Navigation started") that the resident sees in Access activity. No coordinates in logs.

### Consent
- One consent only: a single checkbox on the Consent screen covers storing the house location and letting an assigned delivery partner see the entrance and open directions. No separate directions toggle.
- Settings > Privacy > "Delivery partner access" lets the resident withdraw that consent later (required for consent to be valid). If withdrawn, delivery partners see "Show on map" only until it is turned back on.

## Welcome pictures
Welcome shows 3 pictures that change every 3 seconds (House ID card with QR, house with pin, delivery route to the pin). No dots and nothing to tap. The auto-change stops only when the system "reduce motion" setting is on.
