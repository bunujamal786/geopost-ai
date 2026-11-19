import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import 'package:latlong2/latlong.dart';

import '../../app/routes.dart';
import '../../data/google_maps_services.dart';
import '../../data/registration_repository.dart';
import '../../location/location_capture.dart';
import '../../maps/osm_tiles.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'reg_pin_screen.dart';

/// Moves the camera of whichever map is shown (real Google map, or a fake in
/// tests).
abstract interface class MapMover {
  Future<void> moveTo(LatLng point, double zoom);
  Future<void> zoomBy(double delta);
}

typedef GoogleMapBuilder = Widget Function({
  required LatLng initialCentre,
  required bool hybrid,
  required ValueChanged<LatLng> onMove,
  required VoidCallback onIdle,
  required ValueChanged<MapMover> onReady,
});

/// Entrance pin step (2 of 4) on Google Maps, used only when a Google key is
/// configured. Same behaviour as the OSM picker: the pin is fixed at the
/// centre and the camera centre at "Confirm entrance" is the
/// resident-confirmed entrance. Only Google data on this screen (no OSM).
/// Stored: the resident-confirmed camera centre only — never Google
/// coordinates or place details.
class GooglePinScreen extends StatefulWidget {
  const GooglePinScreen({
    super.key,
    required this.registration,
    required this.locationService,
    required this.google,
    required this.onUnavailable,
    this.editing = false,
    this.mapBuilder = buildGoogleMap,
  });

  final RegistrationRepository registration;
  final LocationCaptureService locationService;
  final GoogleMapsServices google;

  /// Called when Google rejects the key; the app falls back to the OSM picker.
  final VoidCallback onUnavailable;
  final bool editing;
  final GoogleMapBuilder mapBuilder;

  static const searchDebounce = Duration(milliseconds: 400);

  @override
  State<GooglePinScreen> createState() => _GooglePinScreenState();
}

class _GooglePinScreenState extends State<GooglePinScreen> {
  final _searchField = TextEditingController();
  MapMover? _mover;
  Timer? _debounce;
  String? _session;
  List<PlaceSuggestion> _suggestions = const [];
  String? _searchError;
  bool _hybrid = false;
  bool _locating = false;
  bool _placedMyself = false;
  bool _moving = false;
  PlaceAddress? _chip;
  late LatLng _centre;
  LatLng? _lastLookup;

  RegistrationDraft get _draft => widget.registration.draft;

  @override
  void initState() {
    super.initState();
    _centre = _draft.confirmedEntrance ??
        _draft.entranceReading?.latLng ??
        _draft.insideReading?.latLng ??
        OsmTiles.pilotAreaCentre;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchField.dispose();
    super.dispose();
  }

  void _fallBack() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Google map is not available. Using the OSM map instead.')),
    );
    widget.onUnavailable();
  }

  void _onMove(LatLng centre) {
    _centre = centre;
    if (!_moving) {
      setState(() {
        _moving = true;
        _placedMyself = false;
      });
    }
  }

  /// Once per stop: look up the road/area for the chip.
  Future<void> _onIdle() async {
    if (_moving) setState(() => _moving = false);
    final last = _lastLookup;
    if (last != null && const Distance().as(LengthUnit.Meter, last, _centre) < 5) return;
    _lastLookup = _centre;
    try {
      final address = await widget.google.reverse(_centre);
      if (mounted) setState(() => _chip = address);
    } on GoogleApiFailure catch (e) {
      if (e.keyRejected) _fallBack();
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    if (value.trim().length < 3) {
      setState(() {
        _suggestions = const [];
        _searchError = null;
      });
      return;
    }
    _session ??= widget.google.newSessionToken();
    _debounce = Timer(GooglePinScreen.searchDebounce, () => _autocomplete(value.trim()));
  }

  Future<void> _autocomplete(String input) async {
    try {
      final list = await widget.google.autocomplete(input, _session!);
      if (!mounted) return;
      setState(() {
        _suggestions = list;
        _searchError = list.isEmpty ? RegPinScreen.noResult : null;
      });
    } on GoogleApiFailure catch (e) {
      if (e.keyRejected) return _fallBack();
      if (mounted) setState(() => _searchError = RegPinScreen.searchFailed);
    }
  }

  Future<void> _pick(PlaceSuggestion s) async {
    FocusScope.of(context).unfocus();
    final session = _session ?? widget.google.newSessionToken();
    _session = null; // Place Details ends the session.
    setState(() {
      _suggestions = const [];
      _searchField.text = s.label;
      _placedMyself = false;
    });
    try {
      final point = await widget.google.placeLocation(s.placeId, session);
      await _mover?.moveTo(point, 18);
    } on GoogleApiFailure catch (e) {
      if (e.keyRejected) return _fallBack();
      if (mounted) setState(() => _searchError = RegPinScreen.searchFailed);
    }
  }

  Future<void> _centreOnMe() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final reading = await widget.locationService.capture();
      await _mover?.moveTo(reading.latLng, 18);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Centred on your location: ${describeReading(reading)}.')));
      }
    } on LocationCaptureException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _confirm() {
    final point = _centre; // resident-confirmed camera centre
    widget.registration.update((d) {
      d.confirmedEntrance = point;
      d.confirmedAt = DateTime.now().toUtc();
    });
    if (widget.editing && context.canPop()) {
      context.pop();
    } else {
      context.push(AppRoutes.regAddress);
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: GeoColors.paper,
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Semantics(
                    label: 'Map. Move it so the centre pin sits on your entrance.',
                    child: widget.mapBuilder(
                      initialCentre: _centre,
                      hybrid: _hybrid,
                      onMove: _onMove,
                      onIdle: _onIdle,
                      onReady: (m) => _mover = m,
                    ),
                  ),
                ),
                IgnorePointer(
                  child: Align(
                    child: FractionalTranslation(
                      translation: const Offset(0, -0.5),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_chip != null && !_moving)
                            Container(
                              key: const ValueKey('address-chip'),
                              constraints: const BoxConstraints(maxWidth: 240),
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(color: GeoColors.ink, borderRadius: BorderRadius.circular(14)),
                              child: Text(_chip!.chipLabel, maxLines: 2, textAlign: TextAlign.center, style: GeoText.chip.copyWith(color: GeoColors.card)),
                            ),
                          const Icon(Icons.location_on, key: ValueKey('centre-pin'), size: 48, color: GeoColors.coral),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  top: top + 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          GeoBackButton(
                            label: 'Back to GPS readings',
                            onPressed: () => context.canPop() ? context.pop() : context.go(AppRoutes.regGps),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Material(
                              color: GeoColors.card,
                              shape: const StadiumBorder(side: BorderSide(color: GeoColors.stone)),
                              child: TextField(
                                controller: _searchField,
                                onChanged: _onSearchChanged,
                                textInputAction: TextInputAction.search,
                                style: GeoText.input.copyWith(fontSize: 15),
                                decoration: const InputDecoration(
                                  hintText: 'Search road or landmark',
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                  prefixIcon: Icon(Icons.search),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_suggestions.isNotEmpty || _searchError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 56),
                          child: Material(
                            color: GeoColors.card,
                            elevation: 2,
                            borderRadius: BorderRadius.circular(16),
                            child: _searchError != null
                                ? Padding(padding: const EdgeInsets.all(14), child: Text(_searchError!, style: GeoText.note))
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      for (final s in _suggestions.take(5))
                                        ListTile(
                                          minTileHeight: 48,
                                          leading: const Icon(Icons.place_outlined),
                                          title: Text(s.label, maxLines: 2, overflow: TextOverflow.ellipsis),
                                          onTap: () => _pick(s),
                                        ),
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                                        child: Text('Powered by Google', textAlign: TextAlign.end, style: GeoText.note.copyWith(fontSize: 11)),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: Column(
                    children: [
                      MapRoundButton(icon: Icons.add, label: 'Zoom in', onPressed: () => _mover?.zoomBy(1)),
                      const SizedBox(height: 8),
                      MapRoundButton(icon: Icons.remove, label: 'Zoom out', onPressed: () => _mover?.zoomBy(-1)),
                      const SizedBox(height: 8),
                      MapRoundButton(
                        icon: _locating ? Icons.hourglass_top : Icons.my_location,
                        label: 'Centre on my location',
                        onPressed: _centreOnMe,
                      ),
                      const SizedBox(height: 8),
                      MapRoundButton(
                        icon: _hybrid ? Icons.map_outlined : Icons.satellite_alt_outlined,
                        label: _hybrid ? 'Show map' : 'Satellite',
                        onPressed: () => setState(() => _hybrid = !_hybrid),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          PinSheet(
            draft: _draft,
            placedMyself: _placedMyself,
            onPlacedMyself: (v) => setState(() => _placedMyself = v),
            onConfirm: _placedMyself ? _confirm : null,
          ),
        ],
      ),
    );
  }
}

/// The real Google map (google_maps_flutter). Only created when a key is
/// configured; with no key this widget is never built.
Widget buildGoogleMap({
  required LatLng initialCentre,
  required bool hybrid,
  required ValueChanged<LatLng> onMove,
  required VoidCallback onIdle,
  required ValueChanged<MapMover> onReady,
}) {
  return gm.GoogleMap(
    initialCameraPosition: gm.CameraPosition(
      target: gm.LatLng(initialCentre.latitude, initialCentre.longitude),
      zoom: 18,
    ),
    mapType: hybrid ? gm.MapType.hybrid : gm.MapType.normal,
    minMaxZoomPreference: const gm.MinMaxZoomPreference(12, 20),
    myLocationEnabled: false,
    myLocationButtonEnabled: false,
    zoomControlsEnabled: false,
    mapToolbarEnabled: false,
    rotateGesturesEnabled: false,
    tiltGesturesEnabled: false,
    onMapCreated: (c) => onReady(_GoogleMover(c)),
    onCameraMove: (p) => onMove(LatLng(p.target.latitude, p.target.longitude)),
    onCameraIdle: onIdle,
  );
}

class _GoogleMover implements MapMover {
  _GoogleMover(this._c);

  final gm.GoogleMapController _c;

  @override
  Future<void> moveTo(LatLng point, double zoom) =>
      _c.animateCamera(gm.CameraUpdate.newLatLngZoom(gm.LatLng(point.latitude, point.longitude), zoom));

  @override
  Future<void> zoomBy(double delta) => _c.animateCamera(gm.CameraUpdate.zoomBy(delta));
}

/// Chooses the entrance picker: Google when a key is configured and has not
/// been rejected, otherwise the OSM picker with Nominatim. Never both.
class EntrancePinScreen extends StatefulWidget {
  const EntrancePinScreen({
    super.key,
    required this.googleKey,
    required this.osmBuilder,
    required this.googleBuilder,
  });

  final String googleKey;
  final WidgetBuilder osmBuilder;
  final Widget Function(BuildContext context, VoidCallback onUnavailable) googleBuilder;

  @override
  State<EntrancePinScreen> createState() => _EntrancePinScreenState();
}

class _EntrancePinScreenState extends State<EntrancePinScreen> {
  bool _googleRejected = false;

  @override
  Widget build(BuildContext context) {
    if (widget.googleKey.isEmpty || _googleRejected) return widget.osmBuilder(context);
    return widget.googleBuilder(context, () => setState(() => _googleRejected = true));
  }
}
