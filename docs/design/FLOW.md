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

## Delivery partner (separate app mode)
DeliveryList -> ScanLabel -> LabelRead -> LabelMatch (or NoMatch) -> DeliveryHouse -> Proof (or DeliveryFailed) -> History. Offline is the no-network state.

## Pilot team (web)
Admin (verification queue) -> AdminAudit

## Navigation (standard hand-off, decided)
- "Start navigation in Maps" opens the phone's maps app with the confirmed entrance as destination (Android: google.navigation intent, fallback to a geo: link). The app does NOT draw its own turn-by-turn route.
- The in-app map with the entrance pin and a rounded distance stays. Coordinates are passed to the maps app only. Never print them in the UI, logs or QR.
- The button shows only on a parcel assigned to this delivery partner AND only if the resident ticked the consent box on the Consent screen. Otherwise show "Show on map" only.
- Each "navigation started" event is written to the access log, and the resident sees it in Activity.
- Consent screen second checkbox: "I allow delivery partners to open directions to my entrance in their maps app, for parcels assigned to them."

## Navigation and entrance pin (standard, like food-delivery apps)
- Entrance pin (RegPin): the pin stays fixed at the centre of the screen and the resident moves/zooms the map under it. Start at the GPS reading, allow zoom to street level, "Use my current location" re-centres. The pin position at confirmation is the resident-confirmed entrance. Never show coordinates.
- Navigate / Delivery house: "Start navigation in Maps" opens the phone's maps app with directions to the entrance (Android: Google Maps URL or geo intent via url_launcher). No in-app turn-by-turn. The in-app map is OSM. Google Maps is built but switched off (no key, no billing); it turns on only if a key is added to mobile/.env later.
- The button shows only for a parcel assigned to this delivery partner AND only if the resident ticked the "delivery partners may open directions" consent box. Otherwise show the map with "Show on map" and no hand-off.
- Every hand-off writes an access-log entry ("Navigation started") visible in the resident's Activity screen. No coordinates in logs.

## Map and navigation standard (added)
- Entrance pin (RegPin): fixed centre pin, map moves under it. Search bar for a road or landmark, "centre on my location" button, address chip above the pin, resident ticks "I placed it myself", then Confirm. Max zoom to street level. Show three values separately: inside reading, entrance GPS reading, resident-confirmed entrance.
- Search uses OSM Nominatim from the app (max 1 request per second, app User-Agent, search on submit only, as Nominatim's policy requires); the address chip uses a Nominatim reverse lookup after the map stops moving. Google Places Autocomplete (session tokens, debounce) and Google Geocoding are built but switched off; they are used only if a Google key is added to mobile/.env later. No backend and no emulator-only addresses in phone code paths.
- Delivery house: map with the delivery partner position, entrance pin, distance and ETA. "Start navigation" opens the phone's maps app (Android intent or Google Maps directions URL, driving mode) for the assigned parcel only. If no maps app, stay on the in-app map.
- Navigation start is logged and shown to the resident in Access activity. Coordinates are passed to the maps app but are never displayed in GEOPOST screens or logs.
- One consent only (Consent screen, a single checkbox) covers storing the house location and letting an assigned delivery partner see the entrance and open directions. No separate directions toggle.
- Settings > Privacy > "Delivery partner access" lets the resident withdraw that consent later (required for consent to be valid). If withdrawn, delivery partners see "Show on map" only until it is turned back on.

## Welcome pictures
Welcome shows 3 pictures that change every 3 seconds (House ID card with QR, house with pin, delivery route to the pin). No dots and nothing to tap. The auto-change stops only when the system "reduce motion" setting is on.
