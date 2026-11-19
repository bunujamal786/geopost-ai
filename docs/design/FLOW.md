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
- Map provider (owner decision 2026-11-19, updated): OSM + Nominatim is the main map on every map screen (entrance pin, Navigate, Delivery house). Google Maps is built but switched off (no key, no billing). It turns on only if a key is added to mobile/.env later; then the provider is decided once per app session, with OSM as the automatic fallback if Google rejects the key. One provider per screen; Google content is never drawn on an OSM map. Store only the point and address text the resident confirms, never Google's coordinates or place details.

## Resident (the resident only does two things: mark the house, then give the household details)
1. Welcome -> Login -> Otp -> Consent -> HomeNew (not registered)
2. HomeNew -> RegGps (GpsDenied if blocked) -> RegPin -> RegAddress (house details, road/area/PIN pre-filled from the pin) -> RegReview -> RegDone
3. RegDone -> HouseholdEmpty -> AddMember -> Household -> Member
4. Registered: Home, Main (House ID card), Photo (gate photo and landmarks, added later from the ID card), Share, Navigate, Activity, Notifications, Settings, Language, ReportWrong
- Add member: name required; mobile number optional ("Add it to send an invite link. Leave empty for children or elders without a phone."). With a mobile: an invite is sent and only the masked number is kept ("Invite sent"). Without: the person is added straight away as a household member, with no invite ("Member added").

## Delivery partner (separate app mode)
- Entry: Welcome -> "Delivery partner? Sign in here" (small link under Log in) -> Login in partner mode ("Delivery partner sign in") -> Otp -> DeliveryList. Partners skip Consent and HomeNew (those are for residents) and see no "Register your home" link. Demo: any 6-digit code.
- The mode is remembered on the phone (one on/off flag, no personal data): the next app start opens DeliveryList until "Log out". Log out returns to Welcome and clears the mode.
- DeliveryList -> ScanLabel -> LabelRead -> LabelMatch (or NoMatch) -> DeliveryHouse -> Proof (or DeliveryFailed) -> History. Offline is the no-network state.

## Pilot team (web)
Admin (verification queue) -> AdminAudit

## Map and navigation
### In-app maps
- Provider: OSM + Nominatim (see Decisions; Google Maps is built but switched off).
- Entrance pin (RegPin), like food-delivery apps: the pin stays fixed at the centre of the screen and the resident moves/zooms the map under it. Start at the GPS reading; zoom to street level. Search bar for a road or landmark, "Centre on my location" re-centres, address chip above the pin. The resident ticks "I placed it myself", then Confirm. The pin position at confirmation is the resident-confirmed entrance. Show three values separately: inside reading, entrance GPS reading, resident-confirmed entrance.
- Search uses OSM Nominatim from the app (max 1 request per second, app User-Agent, search on submit only, as Nominatim's policy requires); the address chip uses a Nominatim reverse lookup after the map stops moving. Google Places Autocomplete (session tokens, debounce) and Google Geocoding are built but switched off; they are used only if a Google key is added to mobile/.env later. No backend and no emulator-only addresses in phone code paths.
- Navigate: in-app map with the entrance pin and a rounded distance (distance not built yet: it needs the resident's current position).
- Delivery house: in-app map with the delivery partner position, the entrance pin, distance and ETA.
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
