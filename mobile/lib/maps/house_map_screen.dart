import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../location/location_capture.dart';
import 'osm_tiles.dart';
import 'kml_pilot_loader.dart';

/// Converts every Stage 1 KML feature into flutter_map overlay geometry.
/// No geometry is clipped to the pilot polygon.
class KmlFlutterMapOverlays {
  const KmlFlutterMapOverlays({
    required this.polygons,
    required this.pointMarkers,
    required this.routes,
    required this.bounds,
  });

  final List<Polygon> polygons;
  final List<Marker> pointMarkers;
  final List<Polyline> routes;
  final LatLngBounds bounds;

  factory KmlFlutterMapOverlays.fromData(
    KmlPilotData data, {
    void Function(int index)? onPointTap,
    int? selectedPointIndex,
    Iterable<LatLng> additionalBoundsPoints = const [],
  }) {
    final polygons = <Polygon>[];
    final markers = <Marker>[];
    final routes = <Polyline>[];
    final allCoordinates = <LatLng>[];

    for (final feature in data.polygons) {
      final outer = feature.outerBoundary.map(_toLatLng).toList();
      final holes = feature.innerBoundaries
          .map((ring) => ring.map(_toLatLng).toList())
          .toList();
      allCoordinates
        ..addAll(outer)
        ..addAll(holes.expand((ring) => ring));
      polygons.add(
        Polygon(
          points: outer,
          holePointsList: holes.isEmpty ? null : holes,
          borderColor: const Color(0xFF0866E8),
          borderStrokeWidth: 3,
          color: const Color(0x260866E8),
        ),
      );
    }

    for (var index = 0; index < data.points.length; index++) {
      final feature = data.points[index];
      final position = _toLatLng(feature.coordinate);
      allCoordinates.add(position);
      markers.add(
        Marker(
          key: ValueKey<String>('pilot-point-$index'),
          point: position,
          width: 38,
          height: 42,
          alignment: Alignment.bottomCenter,
          child: Tooltip(
            message: feature.name,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPointTap == null ? null : () => onPointTap(index),
              child: Icon(
                Icons.location_on,
                size: 34,
                color: selectedPointIndex == index
                    ? const Color(0xFFFFB300)
                    : const Color(0xFF0878D1),
              ),
            ),
          ),
        ),
      );
    }

    const routeColors = <Color>[
      Color(0xFFE65100),
      Color(0xFF00897B),
      Color(0xFF8E24AA),
      Color(0xFF3949AB),
    ];
    for (var index = 0; index < data.routes.length; index++) {
      final points = data.routes[index].coordinates.map(_toLatLng).toList();
      allCoordinates.addAll(points);
      routes.add(
        Polyline(
          points: points,
          color: routeColors[index % routeColors.length],
          strokeWidth: 5,
        ),
      );
    }

    allCoordinates.addAll(additionalBoundsPoints);
    if (allCoordinates.isEmpty) {
      throw const FormatException('The pilot KML contains no map geometry.');
    }

    return KmlFlutterMapOverlays(
      polygons: List.unmodifiable(polygons),
      pointMarkers: List.unmodifiable(markers),
      routes: List.unmodifiable(routes),
      bounds: LatLngBounds.fromPoints(allCoordinates),
    );
  }
}

LatLng _toLatLng(KmlCoordinate coordinate) =>
    LatLng(coordinate.latitude, coordinate.longitude);

/// OpenStreetMap entrance picker with the existing Stage 4 GPS callback and
/// LatLng input/result contract.
class HouseMapScreen extends StatefulWidget {
  const HouseMapScreen({
    super.key,
    required this.initialLocation,
    this.locationCaptureService,
    this.onLocationCaptured,
    this.pilotDataFuture,
  });

  final LatLng initialLocation;
  final LocationCaptureService? locationCaptureService;
  final ValueChanged<LocationReading>? onLocationCaptured;
  final Future<KmlPilotData>? pilotDataFuture;

  @override
  State<HouseMapScreen> createState() => _HouseMapScreenState();
}

class _HouseMapScreenState extends State<HouseMapScreen> {

  final TextEditingController _searchController = TextEditingController();
  final MapController _mapController = MapController();
  final GlobalKey _mapViewportKey = GlobalKey();
  final GlobalKey _entranceMarkerKey = GlobalKey();
  /// The pilot KML is optional (owner decision, 2026-11-18): it is loaded
  /// only when the user turns on "Show pilot area", and never blocks or
  /// errors the map.
  Future<KmlPilotData>? _pilotDataFuture;
  KmlPilotData? _pilotData;
  bool _showPilotArea = false;
  bool _loadingPilotArea = false;

  /// True when the current pin came from a GPS reading; false once the pin
  /// is placed by hand (tap, drag, search, pilot point). A hand-placed pin
  /// is never shown as a GPS fix.
  bool _pinFromGps = false;
  bool _tilesFailing = false;
  int _tileLayerGeneration = 0;
  bool _capturingGps = false;
  late final LocationCaptureService _locationCaptureService =
      widget.locationCaptureService ?? LocationCaptureService.device();
  late LatLng _selectedLocation;

  List<Map<String, dynamic>> _searchResults = [];
  bool _searching = false;
  String? _searchError;
  Timer? _searchDebounce;
  int _searchRequestId = 0;
  int? _selectedPilotPointIndex;
  double _zoomLevel = 17;
  LocationReading? _entranceGpsReading;
  bool _entrancePinMoveMode = false;
  int? _activeEntrancePointer;
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    _selectedLocation = widget.initialLocation;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  String get _apiBaseUrl =>
      Platform.isAndroid ? 'http://10.0.2.2:8000' : 'http://127.0.0.1:8000';

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchRequestId++;
    setState(() {
      _searchError = null;
      _searchResults = [];
    });
    if (value.trim().length < 3) {
      setState(() => _searching = false);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 550), _searchAddress);
  }

  Future<void> _searchAddress() async {
    final query = _searchController.text.trim();
    if (query.length < 3) {
      setState(() {
        _searchError = 'Enter at least 3 characters.';
        _searchResults = [];
      });
      return;
    }

    final requestId = ++_searchRequestId;
    setState(() {
      _searching = true;
      _searchError = null;
    });

    try {
      final uri = Uri.parse('$_apiBaseUrl/api/v1/geocoding/search')
          .replace(queryParameters: {'q': query, 'limit': '5'});
      final response = await http
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('Backend returned HTTP ${response.statusCode}.');
      }
      final decoded = jsonDecode(response.body);
      final rawResults = decoded is Map<String, dynamic>
          ? decoded['results']
          : null;
      if (rawResults is! List) {
        throw const FormatException('Unexpected geocoding response.');
      }
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _searchResults = rawResults
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        if (_searchResults.isEmpty) {
          _searchError = 'No matching places found. Try a nearby landmark.';
        }
      });
    } catch (error) {
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _searchError = 'Address search failed: $error';
        _searchResults = [];
      });
    } finally {
      if (mounted && requestId == _searchRequestId) {
        setState(() => _searching = false);
      }
    }
  }

  void _selectSearchResult(Map<String, dynamic> result) {
    final latitude = result['lat'];
    final longitude = result['lon'];
    if (latitude is! num || longitude is! num) {
      setState(
        () => _searchError = 'The address result has no valid coordinates.',
      );
      return;
    }

    final location = LatLng(latitude.toDouble(), longitude.toDouble());
    setState(() {
      _selectedLocation = location;
      _pinFromGps = false;
      _selectedPilotPointIndex = null;
      _searchResults = [];
      _searchError = null;
      _searchController.text = result['formatted']?.toString() ?? '';
      _zoomLevel = 17;
    });
    _searchDebounce?.cancel();
    if (_mapReady) _mapController.move(location, 17);
  }

  void _placeEntrance(LatLng position, {bool announce = false}) {
    setState(() {
      _selectedLocation = position;
      _pinFromGps = false;
      _selectedPilotPointIndex = null;
    });
    if (announce) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('House entrance pin moved to the selected point.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  void _onEntrancePointerDown(PointerDownEvent event) {
    if (!_entrancePinMoveMode) return;
    final renderObject = _entranceMarkerKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox) return;
    final origin = renderObject.localToGlobal(Offset.zero);
    final markerRect = origin & renderObject.size;
    if (markerRect.inflate(8).contains(event.position)) {
      _activeEntrancePointer = event.pointer;
    }
  }

  void _onEntrancePointerMove(PointerMoveEvent event) {
    if (!_entrancePinMoveMode || event.pointer != _activeEntrancePointer) {
      return;
    }
    final renderObject = _mapViewportKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !_mapReady) return;
    final offset = renderObject.globalToLocal(event.position);
    final camera = _mapController.camera;
    if (offset.dx < 0 ||
        offset.dy < 0 ||
        offset.dx > camera.size.width ||
        offset.dy > camera.size.height) {
      return;
    }
    _placeEntrance(camera.screenOffsetToLatLng(offset));
  }

  void _onEntrancePointerEnd(PointerEvent event) {
    if (event.pointer == _activeEntrancePointer) {
      _activeEntrancePointer = null;
    }
  }

  void _fitPilotGeometry(KmlPilotData data) {
    if (!_mapReady) return;
    final overlays = KmlFlutterMapOverlays.fromData(
      data,
      additionalBoundsPoints: [_selectedLocation],
    );
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: overlays.bounds,
        padding: const EdgeInsets.fromLTRB(48, 48, 48, 225),
      ),
    );
  }

  Future<void> _fitPilotButton() async {
    final data = _pilotData;
    if (data != null) _fitPilotGeometry(data);
  }

  /// Turns the optional pilot-area overlay on or off. Loading happens only
  /// here; a missing or broken KML shows a message and the map keeps working.
  Future<void> _togglePilotArea() async {
    if (_showPilotArea) {
      setState(() {
        _showPilotArea = false;
        _selectedPilotPointIndex = null;
      });
      return;
    }
    if (_pilotData == null) {
      setState(() => _loadingPilotArea = true);
      try {
        _pilotDataFuture ??=
            widget.pilotDataFuture ?? KmlPilotLoader.loadAsset();
        final data = await _pilotDataFuture!;
        KmlFlutterMapOverlays.fromData(data); // validates the geometry
        _pilotData = data;
      } catch (_) {
        _pilotDataFuture = null;
        if (mounted) {
          setState(() => _loadingPilotArea = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'The pilot area could not be loaded. The map still works.',
              ),
            ),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _loadingPilotArea = false;
      _showPilotArea = true;
    });
  }

  void _onTileError(TileImage tile, Object error, StackTrace? stackTrace) {
    if (_tilesFailing || !mounted) return;
    setState(() => _tilesFailing = true);
  }

  void _retryTiles() => setState(() {
    _tilesFailing = false;
    _tileLayerGeneration++;
  });

  void _changeZoom(double zoom) {
    final nextZoom = zoom.clamp(3.0, 19.0).toDouble();
    setState(() => _zoomLevel = nextZoom);
    if (_mapReady) _mapController.move(_mapController.camera.center, nextZoom);
  }

  void _zoomBy(double amount) => _changeZoom(_zoomLevel + amount);

  void _centerOnHouse({bool zoomIn = false}) {
    final zoom = zoomIn ? 18.0 : _zoomLevel;
    if (zoomIn) setState(() => _zoomLevel = zoom);
    if (_mapReady) _mapController.move(_selectedLocation, zoom);
  }

  void _resetNorth() {
    if (_mapReady) _mapController.rotate(0);
  }

  void _onMapPositionChanged(MapCamera camera, bool hasGesture) {
    if ((camera.zoom - _zoomLevel).abs() < 0.05) return;
    setState(
      () => _zoomLevel = camera.zoom
          .clamp(OsmTiles.pickerMinZoom, OsmTiles.maxZoom)
          .toDouble(),
    );
  }

  // The camera starts on the entrance pin (initialCenter); it is no longer
  // refitted to the pilot KML, which zoomed far out when the pin was outside
  // the pilot area.
  void _onMapReady() => _mapReady = true;

  Future<void> _goToCurrentLocation() async {
    if (_capturingGps) return;
    setState(() => _capturingGps = true);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Finding your location… keeping the best reading for up to 15 s.'),
          duration: Duration(seconds: 15),
        ),
      );
    try {
      final reading = await _locationCaptureService.capture();
      if (!mounted) return;
      final location = LatLng(reading.latitude, reading.longitude);
      setState(() {
        _selectedLocation = location;
        _entranceGpsReading = reading;
        _pinFromGps = true;
        _selectedPilotPointIndex = null;
        _zoomLevel = 17;
      });
      widget.onLocationCaptured?.call(reading);
      if (_mapReady) _mapController.move(location, 17);
      final poor =
          gpsAccuracyStatus(reading.accuracyMeters) == GpsAccuracyStatus.poor;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Entrance GPS: ${describeReading(reading)}'
              '${poor ? '. Over 20 m: tap the location button to retry.' : '.'}',
            ),
            duration: const Duration(seconds: 6),
          ),
        );
    } catch (error) {
      if (!mounted) return;
      final message = error is LocationCaptureException
          ? error.message
          : 'Could not capture location. Please retry.';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _capturingGps = false);
    }
  }

  Future<void> _copyCoordinates() async {
    final coordinates =
        '${_selectedLocation.latitude.toStringAsFixed(7)}, '
        '${_selectedLocation.longitude.toStringAsFixed(7)}';
    await Clipboard.setData(ClipboardData(text: coordinates));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('House coordinates copied.')));
  }

  Future<void> _showPilotPoints(KmlPilotData data) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.72,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Manjeri–Mongam points (${data.points.length})',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: data.points.length,
                  itemBuilder: (context, index) {
                    final point = data.points[index];
                    return ListTile(
                      leading: CircleAvatar(child: Text('${index + 1}')),
                      title: Text(point.name),
                      subtitle: Text(
                        '${point.coordinate.latitude.toStringAsFixed(6)}, '
                        '${point.coordinate.longitude.toStringAsFixed(6)}',
                      ),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _selectPilotPoint(index, point);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectPilotPoint(int index, KmlPointFeature point) {
    final position = _toLatLng(point.coordinate);
    setState(() {
      _selectedPilotPointIndex = index;
      _selectedLocation = position;
      _zoomLevel = 17;
    });
    if (_mapReady) _mapController.move(position, 17);
  }

  void _usePilotPointAsEntrance(KmlPointFeature point) {
    _placeEntrance(_toLatLng(point.coordinate));
    _changeZoom(17);
  }

  Widget _buildSearchPanel() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onChanged: _onSearchChanged,
                  onSubmitted: (_) {
                    _searchDebounce?.cancel();
                    _searchAddress();
                  },
                  decoration: InputDecoration(
                    hintText: 'Search address, street or landmark',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searching
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchController.clear();
                              _searchDebounce?.cancel();
                              _searchRequestId++;
                              setState(() {
                                _searchResults = [];
                                _searchError = null;
                              });
                            },
                            icon: const Icon(Icons.close),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: _searchAddress,
                  child: const Text('Search'),
                ),
              ),
            ],
          ),
          if (_searchError != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _searchError!,
                  style: const TextStyle(color: Colors.red, fontSize: 12),
                ),
              ),
            ),
          if (_searchResults.isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxHeight: 170),
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border.all(color: Colors.black12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _searchResults.length,
                itemBuilder: (context, index) {
                  final result = _searchResults[index];
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(
                      result['formatted']?.toString() ?? 'Unknown place',
                    ),
                    onTap: () => _selectSearchResult(result),
                  );
                },
              ),
            ),
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(top: 4, left: 4),
              child: Text(
                '© OpenStreetMap contributors',
                style: TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMap() {
    final data = _showPilotArea ? _pilotData : null;
    final overlays = data == null ? null : KmlFlutterMapOverlays.fromData(
      data,
      onPointTap: (index) => _selectPilotPoint(index, data.points[index]),
      selectedPointIndex: _selectedPilotPointIndex,
      additionalBoundsPoints: [_selectedLocation],
    );
    final selectedPoint = data == null || _selectedPilotPointIndex == null
        ? null
        : data.points[_selectedPilotPointIndex!];

    return Stack(
      key: _mapViewportKey,
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onEntrancePointerDown,
          onPointerMove: _onEntrancePointerMove,
          onPointerUp: _onEntrancePointerEnd,
          onPointerCancel: _onEntrancePointerEnd,
          child: FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _selectedLocation,
              initialZoom: _zoomLevel,
              minZoom: OsmTiles.pickerMinZoom,
              maxZoom: OsmTiles.maxZoom,
              interactionOptions: InteractionOptions(
                flags: _entrancePinMoveMode
                    ? InteractiveFlag.all & ~InteractiveFlag.drag
                    : InteractiveFlag.all,
              ),
              onMapReady: _onMapReady,
              onPositionChanged: _onMapPositionChanged,
              onTap: (tapPosition, point) => _placeEntrance(point),
              onLongPress: (tapPosition, point) =>
                  _placeEntrance(point, announce: true),
            ),
            children: [
              TileLayer(
                key: ValueKey<int>(_tileLayerGeneration),
                urlTemplate: OsmTiles.urlTemplate,
                userAgentPackageName: OsmTiles.userAgentPackageName,
                errorTileCallback: _onTileError,
                evictErrorTileStrategy:
                    EvictErrorTileStrategy.notVisibleRespectMargin,
              ),
              if (overlays != null && overlays.polygons.isNotEmpty)
                PolygonLayer(polygons: overlays.polygons),
              if (overlays != null && overlays.routes.isNotEmpty)
                PolylineLayer(polylines: overlays.routes),
              MarkerLayer(
                markers: [
                  ...?overlays?.pointMarkers,
                  Marker(
                    key: const ValueKey<String>('selected-house-entrance'),
                    point: _selectedLocation,
                    width: 58,
                    height: 58,
                    alignment: Alignment.bottomCenter,
                    child: Semantics(
                      key: _entranceMarkerKey,
                      label: 'Selected house entrance marker. Use Move entrance pin to drag.',
                      child: const Icon(
                        Icons.location_pin,
                        color: Colors.red,
                        size: 52,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Positioned(left: 12, top: 12, child: _mapZoomSlider()),
        Positioned(
          right: 12,
          top: 12,
          child: Column(
            children: [
              _mapButton(
                tooltip: 'Zoom in',
                icon: Icons.add,
                onPressed: () => _zoomBy(1),
              ),
              const SizedBox(height: 6),
              _mapButton(
                tooltip: 'Zoom out',
                icon: Icons.remove,
                onPressed: () => _zoomBy(-1),
              ),
              const SizedBox(height: 8),
              _mapButton(
                tooltip: 'Center on house entrance',
                icon: Icons.center_focus_strong,
                onPressed: () => _centerOnHouse(),
              ),
              const SizedBox(height: 6),
              _mapButton(
                tooltip: 'Zoom to house entrance',
                icon: Icons.home_filled,
                onPressed: () => _centerOnHouse(zoomIn: true),
              ),
              const SizedBox(height: 6),
              _mapButton(
                tooltip: 'Reset map direction to north',
                icon: Icons.explore,
                onPressed: _resetNorth,
              ),
              const SizedBox(height: 6),
              _mapButton(
                tooltip: 'Go to my current location',
                icon: Icons.my_location,
                onPressed: _goToCurrentLocation,
              ),
              if (overlays != null) ...[
                const SizedBox(height: 6),
                _mapButton(
                  tooltip: 'Fit all pilot KML geometry',
                  icon: Icons.fit_screen,
                  onPressed: _fitPilotButton,
                ),
              ],
            ],
          ),
        ),
        if (_tilesFailing)
          Positioned(
            left: 12,
            right: 72,
            top: 96,
            child: TileErrorBanner(onRetry: _retryTiles),
          ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: _entranceCard(selectedPoint),
        ),
      ],
    );
  }

  Widget _mapZoomSlider() {
    return Material(
      elevation: 3,
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 185,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Map zoom',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    '${_zoomLevel.toStringAsFixed(1)}x',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
              Slider(
                min: OsmTiles.pickerMinZoom,
                max: OsmTiles.maxZoom,
                divisions: 22,
                value: _zoomLevel
                    .clamp(OsmTiles.pickerMinZoom, OsmTiles.maxZoom)
                    .toDouble(),
                onChanged: _changeZoom,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mapButton({
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return Material(
      color: Colors.white,
      elevation: 3,
      borderRadius: BorderRadius.circular(10),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon),
      ),
    );
  }

  Widget _entranceCard(KmlPointFeature? selectedPoint) {
    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Selected House Entrance',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            if (selectedPoint != null) ...[
              const SizedBox(height: 4),
              Text(
                'Pilot point: ${selectedPoint.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.black54, fontSize: 12),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _usePilotPointAsEntrance(selectedPoint),
                  icon: const Icon(Icons.login, size: 16),
                  label: const Text('Use as entrance'),
                ),
              ),
            ],
            const SizedBox(height: 3),
            Text('Latitude: ${_selectedLocation.latitude.toStringAsFixed(7)}'),
            Text(
              'Longitude: ${_selectedLocation.longitude.toStringAsFixed(7)}',
            ),
            const SizedBox(height: 4),
            // Pin source: a hand-placed pin is never shown as a GPS fix.
            Text(
              _pinFromGps && _entranceGpsReading != null
                  ? 'Pin source: entrance GPS reading, '
                      '${describeReading(_entranceGpsReading!)}'
                  : 'Pin source: placed by hand. This is not a GPS fix; it '
                      'becomes the resident-confirmed entrance when you confirm.',
              style: const TextStyle(fontSize: 12.5),
            ),
            if (!_pinFromGps && _entranceGpsReading != null)
              Text(
                'Last entrance GPS reading (kept separately): '
                '${describeReading(_entranceGpsReading!)}',
                style: const TextStyle(fontSize: 11.5, color: Colors.black54),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _copyCoordinates,
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Copy coordinates'),
              ),
            ),
            const Text(
              'Tap or long-press the map to place the entrance. To drag the '
              'red pin, enable Move entrance pin in the top bar. Pinch or use '
              'the zoom controls to change scale.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => Navigator.pop(context, _selectedLocation),
                icon: const Icon(Icons.check),
                label: const Text('Confirm House Location'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select House Entrance'),
        actions: [
          IconButton(
            tooltip: _entrancePinMoveMode
                ? 'Finish moving entrance pin'
                : 'Move entrance pin',
            onPressed: () => setState(() {
              _entrancePinMoveMode = !_entrancePinMoveMode;
              _activeEntrancePointer = null;
            }),
            icon: Icon(_entrancePinMoveMode ? Icons.pan_tool : Icons.open_with),
          ),
          IconButton(
            tooltip: _showPilotArea ? 'Hide pilot area' : 'Show pilot area',
            onPressed: _loadingPilotArea ? null : _togglePilotArea,
            icon: Icon(
              _showPilotArea ? Icons.layers_clear_outlined : Icons.layers_outlined,
            ),
          ),
          if (_showPilotArea && _pilotData != null)
            IconButton(
              tooltip: 'Browse all pilot points',
              onPressed: () => _showPilotPoints(_pilotData!),
              icon: const Icon(Icons.place_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          _buildSearchPanel(),
          // The map renders immediately; nothing waits for the KML.
          Expanded(child: _buildMap()),
        ],
      ),
    );
  }
}
