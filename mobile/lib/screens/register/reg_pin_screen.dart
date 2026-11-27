import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../app/routes.dart';
import '../../data/registration_repository.dart';
import '../../location/location_capture.dart';
import '../../maps/photon_client.dart';
import '../../maps/osm_tiles.dart';
import '../../maps/satellite.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../start/consent_screen.dart';
import 'reg_widgets.dart';

/// Step 2 of 4: entrance pin (docs/design/screens/RegPin.dc.html and the
/// FLOW.md "Map and navigation standard"): the pin stays fixed at the centre
/// and the resident moves the map under it. The map centre at "Confirm
/// entrance" becomes the resident-confirmed entrance. Coordinates are never
/// shown.
class RegPinScreen extends StatefulWidget {
  const RegPinScreen({
    super.key,
    required this.registration,
    required this.locationService,
    required this.search,
    required this.reverse,
    this.suggest,
    this.editing = false,
    this.satelliteKey = EsriImagery.apiKey,
  });

  final RegistrationRepository registration;
  final LocationCaptureService locationService;
  final AddressSearch search;
  final ReverseGeocoder reverse;

  /// Suggestions while typing (Photon, r7). Null: search on submit only.
  final AddressSuggest? suggest;
  final bool editing;

  /// Esri key from the build environment; empty hides the Satellite toggle.
  final String satelliteKey;

  static const minZoom = 12.0;
  static const maxZoom = 19.0; // street level
  static const lookupPause = Duration(milliseconds: 1100); // <= 1 request/s
  static const dragHint = 'Hold and drag the pin to your gate.';
  static const noResult = 'No result found';
  static const searchFailed = 'Search failed. Move the map instead.';
  static const typingPause = Duration(milliseconds: 500);
  static const pressSearchHint = 'Press Search to look it up';

  /// No suggestion reply after this long (r9, S23 offline test): show
  /// [pressSearchHint] anyway. Offline, a request can hang (no DNS) instead
  /// of failing at once, and the client's own limits (1 s spacing, 8 s
  /// timeout) could keep the box empty for up to 9.5 s.
  static const suggestSlow = Duration(seconds: 4);

  @override
  State<RegPinScreen> createState() => _RegPinScreenState();
}

class _RegPinScreenState extends State<RegPinScreen> {
  final _map = MapController();
  final _searchField = TextEditingController();

  /// While the keyboard is open or the search field has focus, the bottom
  /// panel is hidden so the map, search bar and results stay visible.
  final _searchFocus = FocusNode();
  bool _keyboardWasOpen = false;
  Timer? _lookupTimer;
  int _lookupId = 0;
  List<PlaceResult> _results = const [];
  String? _searchError;
  bool _searching = false;
  Timer? _suggestTimer;
  Timer? _suggestSlowTimer;
  int _suggestId = 0;
  bool _locating = false;
  bool _placedMyself = false;
  /// OSM tile health: shows "Map tiles could not load" offline (r9).
  final _tiles = OsmTileWatch();
  bool _satellite = false;
  PlaceAddress? _chip;

  /// The entrance point. It is a marker ON the map: zoom and pan never
  /// change it; only dragging the pin (or My location / a search result)
  /// moves it. Confirm saves this point.
  late LatLng _pin;
  final _mapKey = GlobalKey();
  bool _dragging = false;
  Offset? _dragStartGlobal;
  Offset? _dragStartPinScreen;

  RegistrationDraft get _draft => widget.registration.draft;

  @override
  void initState() {
    super.initState();
    _pin =
        _draft.confirmedEntrance ??
        _draft.entranceReading?.latLng ??
        _draft.insideReading?.latLng ??
        OsmTiles.pilotAreaCentre;
    _scheduleLookup();
    _searchFocus.addListener(() {
      if (mounted) setState(() {});
    });
    _tiles.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _lookupTimer?.cancel();
    _suggestTimer?.cancel();
    _suggestSlowTimer?.cancel();
    _searchFocus.dispose();
    _searchField.dispose();
    _map.dispose();
    _tiles.dispose();
    super.dispose();
  }

  // --- Hold and drag the pin -------------------------------------------
  void _onPinDragStart(LongPressStartDetails d) {
    setState(() => _dragging = true); // the map stops panning while held
    _dragStartGlobal = d.globalPosition;
    _dragStartPinScreen = _map.camera.latLngToScreenOffset(_pin);
  }

  void _onPinDragUpdate(LongPressMoveUpdateDetails d) {
    final start = _dragStartGlobal, pinStart = _dragStartPinScreen;
    if (start == null || pinStart == null) return;
    // Keep the finger's offset from the pin tip while dragging.
    final screen = pinStart + (d.globalPosition - start);
    setState(() {
      _pin = _map.camera.screenOffsetToLatLng(screen);
      _placedMyself = false;
    });
  }

  void _onPinDragEnd(LongPressEndDetails d) {
    setState(() => _dragging = false);
    _dragStartGlobal = null;
    _dragStartPinScreen = null;
    _scheduleLookup();
  }

  void _scheduleLookup() {
    _lookupTimer?.cancel();
    _lookupTimer = Timer(RegPinScreen.lookupPause, () async {
      final id = ++_lookupId;
      final address = await widget.reverse.lookup(_pin);
      if (mounted && id == _lookupId) setState(() => _chip = address);
    });
  }

  // Nominatim's policy forbids search-as-you-type, so typing asks Photon
  // (after 3+ characters and a 500 ms pause); Search still uses Nominatim.
  void _onSearchChanged(String value) {
    _suggestTimer?.cancel();
    _suggestSlowTimer?.cancel();
    _suggestId++; // replies for older text are ignored
    if (_results.isNotEmpty || _searchError != null) {
      setState(() {
        _results = const [];
        _searchError = null;
      });
    }
    final suggest = widget.suggest;
    if (suggest == null || value.trim().length < PhotonClient.minChars) return;
    _suggestTimer = Timer(
      RegPinScreen.typingPause,
      () => _runSuggest(suggest, value.trim()),
    );
  }

  Future<void> _runSuggest(AddressSuggest suggest, String query) async {
    final id = ++_suggestId;
    // Offline the reply may never come in time: the hint must still show.
    _suggestSlowTimer?.cancel();
    _suggestSlowTimer = Timer(RegPinScreen.suggestSlow, () {
      if (mounted && id == _suggestId && !_searching && _results.isEmpty) {
        setState(() => _searchError = RegPinScreen.pressSearchHint);
      }
    });
    List<PlaceResult>? results;
    var failed = false;
    try {
      results = await suggest.suggest(query);
    } catch (_) {
      failed = true; // no popup; the Search key still works
    }
    // Newer text or Search replaced this request: its reply is ignored.
    if (!mounted || id != _suggestId || _searching) return;
    _suggestSlowTimer?.cancel();
    setState(() {
      // null for the newest text means the client dropped it: no results
      // will come, so the hint shows instead of an empty box.
      if (failed || results == null || results.isEmpty) {
        _results = const [];
        _searchError = RegPinScreen.pressSearchHint;
      } else {
        _results = results;
        _searchError = null;
      }
    });
  }

  Future<void> _runSearch() async {
    final query = _searchField.text.trim();
    if (query.length < 2 || _searching) return;
    _suggestTimer?.cancel();
    _suggestSlowTimer?.cancel();
    _suggestId++; // a pending suggestion must not replace these results
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final results = await widget.search.search(query);
      if (!mounted) return;
      setState(() {
        _results = results;
        if (results.isEmpty) _searchError = RegPinScreen.noResult;
      });
    } catch (error) {
      if (kDebugMode) {
        debugPrint('GEOPOST search error: ${error.runtimeType}: $error');
      }
      if (mounted) setState(() => _searchError = RegPinScreen.searchFailed);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _pickResult(PlaceResult result) {
    _suggestTimer?.cancel();
    _suggestSlowTimer?.cancel();
    _suggestId++;
    _searchFocus.unfocus(); // closes the keyboard; the panel comes back
    FocusScope.of(context).unfocus();
    setState(() {
      _results = const [];
      _searchError = null;
      _placedMyself = false;
      _searchField.text = result.label;
    });
    _move(result.point, 18);
  }

  /// Moves the pin to [point] and the map to show it (My location, search).
  void _move(LatLng point, double zoom) {
    setState(() => _pin = point);
    _map.move(point, zoom);
    _scheduleLookup();
  }

  void _zoom(double delta) {
    final camera = _map.camera;
    _map.move(
      camera.center,
      (camera.zoom + delta).clamp(RegPinScreen.minZoom, RegPinScreen.maxZoom),
    );
  }

  Future<void> _centreOnMe() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final reading = await widget.locationService.capture();
      if (!mounted) return;
      setState(() => _placedMyself = false);
      _move(reading.latLng, 18);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Centred on your location: ${describeReading(reading)}.',
            ),
          ),
        );
    } on LocationCaptureException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _confirm() {
    final point = _pin; // the pin's point, not the map centre
    widget.registration.update((d) {
      d.confirmedEntrance = point;
      d.confirmedAt = DateTime.now().toUtc();
    });
    if (widget.editing && context.canPop()) {
      context.pop(true); // saved
    } else {
      context.push(AppRoutes.regAddress);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    // Keyboard closed (e.g. back gesture) while the field still has focus:
    // drop the focus so the bottom panel comes back.
    if (_keyboardWasOpen && !keyboardOpen && _searchFocus.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.unfocus();
      });
    }
    _keyboardWasOpen = keyboardOpen;
    final typing = keyboardOpen || _searchFocus.hasFocus;
    return Scaffold(
      backgroundColor: GeoColors.paper,
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // Room for results between the search bar and the OSM credit.
                final resultsMax =
                    (box.maxHeight - (topInset + 12 + 48 + 6) - 48).clamp(
                      56.0,
                      5 * 64.0,
                    );
                return Stack(
                  children: [
                    Positioned.fill(
                      child: Semantics(
                        label: 'Map. Hold and drag the pin to your gate.',
                        child: FlutterMap(
                          key: _mapKey,
                          mapController: _map,
                          options: MapOptions(
                            initialCenter: _pin,
                            initialZoom: 18,
                            minZoom: RegPinScreen.minZoom,
                            maxZoom: RegPinScreen.maxZoom,
                            backgroundColor: const Color(0xFFEFEBE3),
                            interactionOptions: InteractionOptions(
                              // No rotation; no map movement while the pin is held.
                              flags: _dragging
                                  ? InteractiveFlag.none
                                  : InteractiveFlag.all &
                                        ~InteractiveFlag.rotate,
                            ),
                          ),
                          children: [
                            TileLayer(
                              key: ValueKey(
                                '${_satellite ? 'sat' : 'osm'}-${_tiles.generation}',
                              ),
                              urlTemplate: _satellite
                                  ? EsriImagery.urlTemplate
                                  : OsmTiles.urlTemplate,
                              userAgentPackageName:
                                  OsmTiles.userAgentPackageName,
                              tileProvider: _satellite
                                  ? EsriImagery.tileProvider(
                                      widget.satelliteKey,
                                    )
                                  : _tiles.provider,
                              maxNativeZoom: _satellite ? 18 : 19,
                              errorTileCallback: _tiles.onTileError,
                              evictErrorTileStrategy: EvictErrorTileStrategy
                                  .notVisibleRespectMargin,
                            ),
                            MarkerLayer(
                              markers: [
                                Marker(
                                  point: _pin,
                                  width: 240,
                                  height: 120,
                                  // The child sits above the point: the pin's tip
                                  // marks the entrance.
                                  alignment: Alignment.topCenter,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      if (_chip != null)
                                        IgnorePointer(
                                          child: Container(
                                            key: const ValueKey('address-chip'),
                                            constraints: const BoxConstraints(
                                              maxWidth: 240,
                                            ),
                                            margin: const EdgeInsets.only(
                                              bottom: 6,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: GeoColors.ink,
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                            child: Text(
                                              _chip!.chipLabel,
                                              maxLines: 2,
                                              textAlign: TextAlign.center,
                                              style: GeoText.chip.copyWith(
                                                color: GeoColors.card,
                                              ),
                                            ),
                                          ),
                                        ),
                                      Semantics(
                                        label: 'Entrance pin. Hold and drag to move it.',
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onLongPressStart: _onPinDragStart,
                                          onLongPressMoveUpdate:
                                              _onPinDragUpdate,
                                          onLongPressEnd: _onPinDragEnd,
                                          child: SizedBox(
                                            width: 56,
                                            height: 56,
                                            child: Align(
                                              alignment: Alignment.bottomCenter,
                                              child: Icon(
                                                Icons.location_on,
                                                key: const ValueKey(
                                                  'entrance-pin',
                                                ),
                                                size: _dragging ? 56 : 48,
                                                color: GeoColors.coral,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Credit drawn under the search area: while choosing a
                    // result on a small screen the list may cover it briefly.
                    Positioned(
                      left: 12,
                      bottom: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Text(
                            _satellite
                                ? EsriImagery.attribution
                                : OsmTiles.attribution,
                            style: GeoText.note.copyWith(
                              fontSize: 10.5,
                              color: const Color(0xFF4F4B44),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      top: topInset + 12,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              GeoBackButton(
                                label: 'Back to GPS readings',
                                onPressed: () => context.canPop()
                                    ? context.pop()
                                    : context.go(AppRoutes.regGps),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Material(
                                  color: GeoColors.card,
                                  shape: const StadiumBorder(
                                    side: BorderSide(color: GeoColors.stone),
                                  ),
                                  child: TextField(
                                    key: const ValueKey('pin-search-field'),
                                    controller: _searchField,
                                    focusNode: _searchFocus,
                                    textInputAction: TextInputAction.search,
                                    onChanged: _onSearchChanged,
                                    onSubmitted: (_) => _runSearch(),
                                    style: GeoText.input.copyWith(fontSize: 15),
                                    decoration: InputDecoration(
                                      hintText: 'Search road or landmark',
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 14,
                                          ),
                                      suffixIcon: _searching
                                          ? const Padding(
                                              padding: EdgeInsets.all(14),
                                              child: SizedBox.square(
                                                dimension: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              ),
                                            )
                                          : IconButton(
                                              tooltip: 'Search',
                                              onPressed: _runSearch,
                                              icon: const Icon(Icons.search),
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_results.isNotEmpty || _searchError != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6, left: 56),
                              child: Material(
                                color: GeoColors.card,
                                elevation: 2,
                                borderRadius: BorderRadius.circular(16),
                                child: _searchError != null
                                    ? Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Text(
                                          _searchError!,
                                          style: GeoText.note,
                                        ),
                                      )
                                    : ConstrainedBox(
                                        // Above the keyboard; scrolls if needed.
                                        constraints: BoxConstraints(
                                          maxHeight: resultsMax,
                                        ),
                                        child: ListView(
                                          key: const ValueKey(
                                            'pin-search-results',
                                          ),
                                          shrinkWrap: true,
                                          padding: EdgeInsets.zero,
                                          children: [
                                            for (final r in _results.take(5))
                                              ListTile(
                                                minTileHeight: 48,
                                                leading: const Icon(
                                                  Icons.place_outlined,
                                                ),
                                                title: Text(
                                                  r.label,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                onTap: () => _pickResult(r),
                                              ),
                                          ],
                                        ),
                                      ),
                              ),
                            ),
                          // While typing the panel is hidden: the tiles
                          // message shows here instead.
                          if (_tiles.failing && typing)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: TileErrorBanner(onRetry: _tiles.retry),
                            ),
                        ],
                      ),
                    ),
                    if (!typing)
                      Positioned(
                        right: 16,
                        bottom: 16,
                        child: Column(
                          children: [
                            MapRoundButton(
                              icon: Icons.add,
                              label: 'Zoom in',
                              onPressed: () => _zoom(1),
                            ),
                            const SizedBox(height: 8),
                            MapRoundButton(
                              icon: Icons.remove,
                              label: 'Zoom out',
                              onPressed: () => _zoom(-1),
                            ),
                            const SizedBox(height: 8),
                            MapRoundButton(
                              icon: _locating
                                  ? Icons.hourglass_top
                                  : Icons.my_location,
                              label: 'Centre on my location',
                              onPressed: _centreOnMe,
                            ),
                            if (widget.satelliteKey.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              MapRoundButton(
                                icon: _satellite
                                    ? Icons.map_outlined
                                    : Icons.satellite_alt_outlined,
                                label: _satellite ? 'Show map' : 'Satellite',
                                onPressed: () => setState(() {
                                  _satellite = !_satellite;
                                  // the old layer disposed its provider
                                  _tiles.retry();
                                }),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          if (!typing)
            PinSheet(
              hint: RegPinScreen.dragHint,
              draft: _draft,
              placedMyself: _placedMyself,
              onPlacedMyself: (v) => setState(() => _placedMyself = v),
              onConfirm: _placedMyself ? _confirm : null,
              // In the panel, not over the map: on a short map area it
              // would cover the pin and block the drag (r9).
              notice: _tiles.failing
                  ? TileErrorBanner(onRetry: _tiles.retry)
                  : null,
            ),
        ],
      ),
    );
  }
}

class MapRoundButton extends StatelessWidget {
  const MapRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: GeoColors.card,
      elevation: 2,
      shape: const CircleBorder(side: BorderSide(color: GeoColors.stone)),
      child: IconButton(
        tooltip: label,
        onPressed: onPressed,
        icon: Icon(icon, color: GeoColors.text),
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
    );
  }
}

class PinSheet extends StatelessWidget {
  const PinSheet({
    super.key,
    required this.draft,
    required this.placedMyself,
    required this.onPlacedMyself,
    required this.onConfirm,
    this.notice,
    this.hint =
        'Move the map so the pin sits on the gate or door a delivery '
        'partner should reach. Tap the target button to start from your location.',
  });

  final String hint;
  final RegistrationDraft draft;
  final bool placedMyself;
  final ValueChanged<bool> onPlacedMyself;
  final VoidCallback? onConfirm;

  /// Shown at the top of the panel (e.g. the map tiles message).
  final Widget? notice;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.55,
      ),
      decoration: const BoxDecoration(
        color: GeoColors.card,
        border: Border(top: BorderSide(color: GeoColors.stone)),
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(GeoRadii.card),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (notice != null) ...[notice!, const SizedBox(height: 12)],
              const StepEyebrow(step: 2, name: 'Entrance'),
              const SizedBox(height: 6),
              Semantics(
                header: true,
                child: Text(
                  'Place your entrance pin',
                  style: GeoText.title.copyWith(fontSize: 28),
                ),
              ),
              const SizedBox(height: 6),
              Text(hint, style: GeoText.note.copyWith(fontSize: 13.5)),
              const SizedBox(height: 12),
              // The three location values, kept separate.
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _ValueChip(
                    label: 'Inside reading',
                    value: accuracyShort(draft.insideReading),
                  ),
                  _ValueChip(
                    label: 'Entrance GPS',
                    value: accuracyShort(draft.entranceReading),
                  ),
                  _ValueChip(
                    label: 'Your pin',
                    value: placedMyself ? 'Placed by you' : 'Not confirmed',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ConsentCheckbox(
                value: placedMyself,
                label: 'This pin marks my entrance. I placed it myself.',
                onChanged: onPlacedMyself,
              ),
              const SizedBox(height: 10),
              PrimaryPillButton(
                label: 'Confirm entrance',
                onPressed: onConfirm,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ValueChip extends StatelessWidget {
  const _ValueChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: GeoColors.paper,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: GeoColors.stone),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label.toUpperCase(),
              style: GeoText.eyebrow.copyWith(fontSize: 10),
            ),
            const SizedBox(height: 2),
            Text(value, style: GeoText.label.copyWith(fontSize: 13.5)),
          ],
        ),
      ),
    );
  }
}
