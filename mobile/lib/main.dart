import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'app/router.dart';
import 'app/session.dart';
import 'app/session_store.dart';
import 'location/location_capture.dart';
import 'maps/house_map_screen.dart' as osm_map;
import 'maps/osm_tiles.dart';
import 'theme/geopost_theme.dart';

// Android emulator -> host Mac backend.
// iOS simulator -> localhost backend.
String get apiBaseUrl {
  if (Platform.isAndroid) {
    return 'http://10.0.2.2:8000';
  }
  return 'http://127.0.0.1:8000';
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Delivery-partner mode is remembered on this phone until "Log out".
  final store = PrefsSessionStore();
  final deliveryMode = await store.loadDeliveryMode();
  runApp(
    GeoPostApp(
      session: AppSession(
        language: deviceLanguage(),
        deliveryMode: deliveryMode,
        store: store,
      ),
    ),
  );
}

class GeoPostApp extends StatefulWidget {
  const GeoPostApp({super.key, this.initialLocation, this.session});

  /// Optional session (tests); defaults to a new, unregistered demo session.
  final AppSession? session;

  /// Optional start route (tests). Otherwise the platform's initial route,
  /// e.g. `flutter run --route /dev/screens`, or `/`.
  final String? initialLocation;

  @override
  State<GeoPostApp> createState() => _GeoPostAppState();
}

class _GeoPostAppState extends State<GeoPostApp> {
  late final GoRouter _router = createRouter(
    initialLocation: widget.initialLocation,
    session: widget.session ?? AppSession(language: deviceLanguage()),
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'GEOPOST AI',
      debugShowCheckedModeBanner: false,
      theme: GeoTheme.light(),
      routerConfig: _router,
    );
  }
}

// The welcome screen now lives in lib/screens/start/welcome_screen.dart
// (build step 3). The previous blue version is in backups/2026-11-18-step3-start-before-edit/.

// --------------------------------------------------
// CITIZEN REGISTRATION SCREEN
// --------------------------------------------------

enum _LocationCaptureKind {
  initial('Initial location'),
  entrance('Entrance GPS location');

  const _LocationCaptureKind(this.label);

  final String label;
}

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key, this.locationCaptureService});

  final LocationCaptureService? locationCaptureService;

  @override
  State<RegistrationScreen> createState() =>
      _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();

  late final LocationCaptureService _locationCaptureService =
      widget.locationCaptureService ?? LocationCaptureService.device();

  final nameController = TextEditingController();
  final mobileController = TextEditingController();
  final houseController = TextEditingController();
  final addressController = TextEditingController();
  final landmarkController = TextEditingController();

  LocationReading? initialLocationReading;
  LocationReading? entranceGpsReading;
  LatLng? confirmedHouseLocation;
  DateTime? entranceConfirmationTimestamp;

  _LocationCaptureKind? _capturingLocation;

  HouseLocationCapture get _houseLocationCapture => HouseLocationCapture(
    initialLocation: initialLocationReading,
    entranceGpsLocation: entranceGpsReading,
    confirmedEntrance: confirmedHouseLocation,
    entranceConfirmationTimestamp: entranceConfirmationTimestamp,
  );

  @override
  void dispose() {
    nameController.dispose();
    mobileController.dispose();
    houseController.dispose();
    addressController.dispose();
    landmarkController.dispose();
    super.dispose();
  }

  // ------------------------------------------------
  // CAPTURE GPS
  // ------------------------------------------------

  Future<void> _captureLocation(_LocationCaptureKind kind) async {
    if (_capturingLocation != null) return;
    setState(() => _capturingLocation = kind);
    try {
      final reading = await _locationCaptureService.capture();

      if (!mounted) return;
      setState(() {
        if (kind == _LocationCaptureKind.initial) {
          initialLocationReading = reading;
        } else {
          entranceGpsReading = reading;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${kind.label} captured: ${describeReading(reading)}.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      final message = error is LocationCaptureException
          ? error.message
          : 'Could not capture location. Please retry.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) {
        setState(() => _capturingLocation = null);
      }
    }
  }

  void _recordEntranceGpsReading(LocationReading reading) {
    if (!mounted) return;
    setState(() => entranceGpsReading = reading);
  }

  // ------------------------------------------------
  // OPEN HOUSE LOCATION MAP
  // ------------------------------------------------

  Future<void> openHouseMap() async {
    final result = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => osm_map.HouseMapScreen(
          initialLocation: confirmedHouseLocation ??
              entranceGpsReading?.latLng ??
              initialLocationReading?.latLng ??
              OsmTiles.pilotAreaCentre,
          locationCaptureService: _locationCaptureService,
          onLocationCaptured: _recordEntranceGpsReading,
        ),
      ),
    );

    if (result != null) {
      setState(() {
        confirmedHouseLocation = result;
        entranceConfirmationTimestamp = DateTime.now().toUtc();
      });
    }
  }

  // ------------------------------------------------
  // REVIEW REGISTRATION
  // ------------------------------------------------

  void reviewRegistration() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (confirmedHouseLocation == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please select and confirm your house entrance on the map.',
          ),
        ),
      );
      return;
    }

    final locationCapture = _houseLocationCapture;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Review Registration & Entrance'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                reviewRow('Name', nameController.text),
                reviewRow('Mobile', mobileController.text),
                reviewRow('House', houseController.text),
                reviewRow('Address', addressController.text),
                reviewRow('Landmark', landmarkController.text),
                const Divider(height: 24),
                const Text(
                  'Location review',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                _reviewReading(
                  'Inside / Initial Location',
                  locationCapture.initialLocation,
                ),
                _reviewReading(
                  'Outside / Entrance GPS Location',
                  locationCapture.entranceGpsLocation,
                ),
                if (locationCapture.initialLocation != null &&
                    locationCapture.entranceGpsLocation != null)
                  reviewRow(
                    'Distance between captured points',
                    '${gpsPointSeparationMeters(
                      locationCapture.initialLocation!,
                      locationCapture.entranceGpsLocation!,
                    ).toStringAsFixed(1)} m (coordinate separation only; '
                        'accuracy is shown separately)',
                  ),
                reviewRow(
                  'Final resident-confirmed entrance (placed by the '
                  'resident; not a GPS fix)',
                  'Pin set on the map. Location saved (not shown: coordinates never appear in the app).',
                ),
                reviewRow(
                  'Entrance confirmation time',
                  _formatTimestamp(
                    locationCapture.entranceConfirmationTimestamp!,
                  ),
                ),
                reviewRow(
                  'Location status',
                  '${locationCapture.verificationStatus.label}. This is not '
                      'independent verification or proof of ownership.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Edit'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext);

                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Review completed. Backend registration '
                      'will be connected in the next step.',
                    ),
                  ),
                );
              },
              child: const Text('Confirm Registration'),
            ),
          ],
        );
      },
    );
  }

  Widget _reviewReading(String title, LocationReading? reading) {
    if (reading == null) {
      return reviewRow(title, 'Not captured.');
    }

    final status = gpsAccuracyStatus(reading.accuracyMeters);
    return reviewRow(
      title,
      'Location saved (not shown: coordinates never appear in the app).\n'
          'Accuracy: ±${reading.accuracyMeters.toStringAsFixed(1)} m '
          '(${status.label})\n'
          'Status: GPS captured; not independently verified.\n'
          'Captured: ${_formatTimestamp(reading.capturedAt)}',
    );
  }

  String _formatTimestamp(DateTime timestamp) =>
      '${timestamp.toLocal().toString()} local time';

  Widget reviewRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(value),
        ],
      ),
    );
  }

  Widget _locationCaptureCard({
    required String title,
    required String description,
    required _LocationCaptureKind kind,
    required LocationReading? reading,
    required String firstCaptureLabel,
    required String retryLabel,
  }) {
    final isCapturing = _capturingLocation == kind;
    final anotherCaptureIsActive =
        _capturingLocation != null && _capturingLocation != kind;
    final accuracy = reading == null
        ? null
        : gpsAccuracyStatus(reading.accuracyMeters);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(description),
            if (reading != null) ...[
              const SizedBox(height: 10),
              const Text('Location saved (not shown: coordinates never appear in the app).'),
              Text(
                'Accuracy: ±${reading.accuracyMeters.toStringAsFixed(1)} m '
                '— ${accuracy!.label} (${accuracy.rangeLabel})',
              ),
              Text('Captured: ${_formatTimestamp(reading.capturedAt)}'),
              if (accuracy == GpsAccuracyStatus.poor)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Poor-accuracy GPS (over 20 m) is only a location '
                    'candidate, not a verified entrance. Retry near an '
                    'outdoor opening or adjust the pin on the map.',
                    style: TextStyle(color: Colors.deepOrange),
                  ),
                ),
            ] else ...[
              const SizedBox(height: 8),
              const Text('No reading captured yet.'),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _capturingLocation == null
                    ? () => _captureLocation(kind)
                    : null,
                icon: isCapturing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.gps_fixed),
                label: Text(
                  isCapturing
                      ? 'Finding the best GPS reading (up to 15 s)…'
                      : anotherCaptureIsActive
                      ? 'Another capture is in progress'
                      : reading == null
                      ? firstCaptureLabel
                      : accuracy == GpsAccuracyStatus.poor
                      ? 'Retry for better accuracy (over 20 m)'
                      : retryLabel,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildField({
    required String label,
    required String hint,
    required TextEditingController controller,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            maxLines: maxLines,
            validator: validator ??
                (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter $label';
                  }
                  return null;
                },
            decoration: InputDecoration(
              hintText: hint,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Citizen Registration'),
        backgroundColor: Colors.white,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            buildField(
              label: 'Resident Full Name',
              hint: 'Enter your full name',
              controller: nameController,
            ),
            buildField(
              label: 'Mobile Number',
              hint: 'Enter 10-digit mobile number',
              controller: mobileController,
              keyboardType: TextInputType.phone,
              validator: (value) {
                if (value == null ||
                    !RegExp(r'^[6-9][0-9]{9}$').hasMatch(value.trim())) {
                  return 'Enter a valid 10-digit Indian mobile number';
                }
                return null;
              },
            ),
            buildField(
              label: 'House Name / Number',
              hint: 'Enter house name or number',
              controller: houseController,
            ),
            buildField(
              label: 'Full Address',
              hint: 'House number, street, locality, district',
              controller: addressController,
              maxLines: 3,
            ),
            buildField(
              label: 'Nearby Landmark',
              hint: 'Example: Near Government School',
              controller: landmarkController,
            ),

            _locationCaptureCard(
              title: 'Inside / Initial Location',
              description:
                  'Capture this first reading from inside the house. Indoor '
                  'GPS can be less accurate; this is a candidate location, '
                  'not a verified entrance.',
              kind: _LocationCaptureKind.initial,
              reading: initialLocationReading,
              firstCaptureLabel: 'Capture Initial Location',
              retryLabel: 'Retry Initial GPS Capture',
            ),

            const SizedBox(height: 10),

            _locationCaptureCard(
              title: 'Outside / Entrance GPS Location',
              description:
                  'After the initial reading, move near or outside the main '
                  'entrance and capture a separate GPS reading. This will not '
                  'replace the initial location.',
              kind: _LocationCaptureKind.entrance,
              reading: entranceGpsReading,
              firstCaptureLabel: 'Capture Entrance GPS Location',
              retryLabel: 'Retry Entrance GPS Capture',
            ),

            const SizedBox(height: 14),

            // HOUSE ENTRANCE MAP CARD
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.home_work,
                          color: Color(0xFF0866E8),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Final Entrance Location',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      confirmedHouseLocation == null
                          ? 'No entrance pin confirmed yet.'
                          : 'Resident-confirmed entrance set on the map '
                              '(not a GPS fix).\n'
                              'Confirmed at: '
                              '${_formatTimestamp(entranceConfirmationTimestamp!)}',
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: openHouseMap,
                        icon: const Icon(Icons.map),
                        label: const Text('Select or Adjust Entrance on Map'),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: reviewRegistration,
                child: const Text(
                  'Review Registration',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Center(
              child: Text(
                'GEOPOST AI • Digital Address Intelligence',
                style: TextStyle(
                  color: Colors.grey,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// HOUSE LOCATION MAP + GEOAPIFY ADDRESS SEARCH
// --------------------------------------------------

class HouseMapScreen extends StatefulWidget {
  final LatLng initialLocation;

  const HouseMapScreen({
    super.key,
    required this.initialLocation,
  });

  @override
  State<HouseMapScreen> createState() => _HouseMapScreenState();
}

class _HouseMapScreenState extends State<HouseMapScreen> {
  final MapController mapController = MapController();
  final searchController = TextEditingController();

  late LatLng selectedLocation;

  List<dynamic> searchResults = [];
  bool searching = false;
  String? searchError;
  Timer? _searchDebounce;
  int _searchRequestId = 0;
  double _zoomLevel = 16;
  bool _showSearchTips = true;
  bool _showSatellite = false;

  @override
  void initState() {
    super.initState();
    selectedLocation = widget.initialLocation;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    searchController.dispose();
    mapController.dispose();
    super.dispose();
  }

  // ------------------------------------------------
  // SEARCH ADDRESS THROUGH OUR FASTAPI BACKEND
  // ------------------------------------------------

  // Wait briefly after typing before asking the backend for suggestions.
  void onSearchTextChanged(String value) {
    _searchDebounce?.cancel();
    // Invalidate any older request so stale suggestions cannot replace newer ones.
    _searchRequestId++;

    setState(() {
      searchError = null;
      searchResults = [];
    });

    if (value.trim().length < 3) {
      setState(() => searching = false);
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 550), () {
      searchAddress();
    });
  }

  Future<void> searchAddress() async {
    final query = searchController.text.trim();

    if (query.length < 3) {
      setState(() {
        searchError = 'Enter at least 3 characters.';
        searchResults = [];
      });
      return;
    }

    final requestId = ++_searchRequestId;
    setState(() {
      searching = true;
      searchError = null;
    });

    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/geocoding/search',
      ).replace(
        queryParameters: {'q': query, 'limit': '5'},
      );

      final response = await http
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw Exception(
          'Backend returned HTTP ${response.statusCode}: ${response.body}',
        );
      }

      final data = jsonDecode(response.body);
      final results = data['results'];

      if (results is! List) {
        throw Exception('Unexpected geocoding response.');
      }

      if (!mounted || requestId != _searchRequestId) return;

      setState(() {
        searchResults = results;
        searchError = results.isEmpty ? 'No matching places found. Try a nearby landmark or add the town/district.' : null;
        _showSearchTips = false;
      });
    } catch (e) {
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        searchError = 'Address search failed: $e';
        searchResults = [];
      });
    } finally {
      if (mounted && requestId == _searchRequestId) {
        setState(() => searching = false);
      }
    }
  }

  void setZoom(double value) {
    final nextZoom = value.clamp(3.0, 19.0).toDouble();
    setState(() => _zoomLevel = nextZoom);
    mapController.move(mapController.camera.center, nextZoom);
  }

  void zoomIn() => setZoom(mapController.camera.zoom + 1);

  void zoomOut() => setZoom(mapController.camera.zoom - 1);

  void resetMapNorth() {
    mapController.rotate(0);
  }

  void zoomToHouse() {
    setZoom(18);
    mapController.move(selectedLocation, 18);
  }

  void centerOnSelectedPin() {
    mapController.move(selectedLocation, mapController.camera.zoom);
  }

  Future<void> copyCoordinates() async {
    final coordinates =
        '${selectedLocation.latitude.toStringAsFixed(7)}, '
        '${selectedLocation.longitude.toStringAsFixed(7)}';
    await Clipboard.setData(ClipboardData(text: coordinates));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('House coordinates copied.')),
    );
  }

  // ------------------------------------------------
  // SELECT SEARCH RESULT
  // ------------------------------------------------

  void selectSearchResult(dynamic result) {
    final lat = (result['lat'] as num).toDouble();
    final lon = (result['lon'] as num).toDouble();

    final location = LatLng(lat, lon);

    setState(() {
      selectedLocation = location;
      searchResults = [];
      searchError = null;
      searchController.text = result['formatted']?.toString() ?? '';
    });

    _searchDebounce?.cancel();
    setState(() => _zoomLevel = 17);
    mapController.move(location, 17);
  }

  // ------------------------------------------------
  // SELECT GPS LOCATION
  // ------------------------------------------------

  Future<void> goToCurrentLocation() async {
    try {
      final enabled =
          await Geolocator.isLocationServiceEnabled();

      if (!enabled) {
        throw Exception('Enable location services.');
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission denied.');
      }

      final position =
          await Geolocator.getCurrentPosition();

      final location = LatLng(
        position.latitude,
        position.longitude,
      );

      setState(() {
        selectedLocation = location;
      });

      setState(() => _zoomLevel = 17);
      mapController.move(location, 17);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select House Entrance'),
        backgroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: _showSatellite
                ? 'Switch to Street Map'
                : 'Switch to Satellite',
            icon: Icon(
              _showSatellite ? Icons.map_outlined : Icons.satellite_alt,
            ),
            onPressed: () {
              setState(() {
                _showSatellite = !_showSatellite;
              });
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // SEARCH BAR
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: searchController,
                        textInputAction: TextInputAction.search,
                        onChanged: onSearchTextChanged,
                        onSubmitted: (_) {
                          _searchDebounce?.cancel();
                          searchAddress();
                        },
                        decoration: InputDecoration(
                          hintText: 'Search house, street, landmark or place',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: searching
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close),
                                  onPressed: () {
                                    searchController.clear();
                                    _searchDebounce?.cancel();
                                    _searchRequestId++;
                                    setState(() {
                                      searchResults = [];
                                      searchError = null;
                                      _showSearchTips = true;
                                    });
                                  },
                                ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 55,
                      child: ElevatedButton(
                        onPressed: searchAddress,
                        child: const Text('Search'),
                      ),
                    ),
                  ],
                ),
                if (searchResults.isEmpty && searchError == null && _showSearchTips)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Try:', style: TextStyle(fontSize: 11, color: Colors.grey)),
                        ActionChip(
                          avatar: const Icon(Icons.train, size: 15),
                          label: const Text('Tirur Railway Station'),
                          onPressed: () {
                            searchController.text = 'Tirur Railway Station, Tirur, Kerala, India';
                            searchAddress();
                          },
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.location_city, size: 15),
                          label: const Text('Tirur, Kerala'),
                          onPressed: () {
                            searchController.text = 'Tirur, Kerala, India';
                            searchAddress();
                          },
                        ),
                      ],
                    ),
                  ),
                if (searchError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      searchError!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                if (searchResults.isNotEmpty)
                  Container(
                    constraints: const BoxConstraints(maxHeight: 180),
                    margin: const EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.black12),
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: searchResults.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final result = searchResults[index];

                        return ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.location_on,
                            color: Color(0xFF0866E8),
                          ),
                          title: Text(
                            result['formatted']?.toString() ??
                                'Unknown place',
                          ),
                          onTap: () => selectSearchResult(result),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),

          // MAP
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: mapController,
                  options: MapOptions(
                    initialCenter: selectedLocation,
                    initialZoom: _zoomLevel,
                    minZoom: 3,
                    maxZoom: 19,
                    onPositionChanged: (camera, hasGesture) {
                      if ((camera.zoom - _zoomLevel).abs() > 0.01 && mounted) {
                        setState(() => _zoomLevel = camera.zoom);
                      }
                    },
                    onTap: (tapPosition, point) {
                      setState(() {
                        selectedLocation = point;
                      });
                    },
                    onLongPress: (tapPosition, point) {
                      setState(() {
                        selectedLocation = point;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('House pin moved to the selected point.'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName:
                          'com.geopostai.geopost_ai',
                    ),
                    if (_showSatellite)
                      OverlayImageLayer(
                        overlayImages: [
                          OverlayImage(
                            imageProvider: const AssetImage(
                              'assets/images/geopost_sentinel2_true_color.png',
                            ),
                            bounds: LatLngBounds(
                              LatLng(11.154680, 76.031011),
                              LatLng(11.136649, 76.055898),
                            ),
                            opacity: 1.0,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: selectedLocation,
                          width: 55,
                          height: 55,
                          child: const Icon(
                            Icons.location_pin,
                            color: Colors.red,
                            size: 48,
                          ),
                        ),
                      ],
                    ),
                    RichAttributionWidget(
                      attributions: [
                        TextSourceAttribution(
                          '© OpenStreetMap contributors',
                        ),
                      ],
                    ),
                  ],
                ),

                // Extra map tools: zoom buttons, zoom slider, recenter and GPS.
                Positioned(
                  left: 12,
                  top: 12,
                  child: Material(
                    color: Colors.white,
                    elevation: 3,
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 190,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Map zoom', style: TextStyle(fontWeight: FontWeight.w600)),
                                Text('${_zoomLevel.toStringAsFixed(1)}x', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                              ],
                            ),
                            Slider(
                              min: 3,
                              max: 19,
                              divisions: 32,
                              value: _zoomLevel.clamp(3.0, 19.0).toDouble(),
                              onChanged: setZoom,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 14,
                  top: 14,
                  child: Column(
                    children: [
                      Material(
                        color: Colors.white,
                        elevation: 3,
                        borderRadius: BorderRadius.circular(10),
                        child: Column(
                          children: [
                            IconButton(
                              tooltip: 'Zoom in',
                              onPressed: zoomIn,
                              icon: const Icon(Icons.add),
                            ),
                            const Divider(height: 1),
                            IconButton(
                              tooltip: 'Zoom out',
                              onPressed: zoomOut,
                              icon: const Icon(Icons.remove),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'centerSelectedPin',
                        tooltip: 'Center selected house pin',
                        onPressed: centerOnSelectedPin,
                        child: const Icon(Icons.center_focus_strong),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'zoomToHouse',
                        tooltip: 'Zoom to house entrance',
                        onPressed: zoomToHouse,
                        child: const Icon(Icons.home_filled),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'resetNorth',
                        tooltip: 'Reset map direction to north',
                        onPressed: resetMapNorth,
                        child: const Icon(Icons.explore),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'currentLocation',
                        tooltip: 'Go to my current location',
                        onPressed: goToCurrentLocation,
                        child: const Icon(Icons.my_location),
                      ),
                    ],
                  ),
                ),

                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Selected House Entrance',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Latitude: '
                            '${selectedLocation.latitude.toStringAsFixed(7)}',
                          ),
                          Text(
                            'Longitude: '
                            '${selectedLocation.longitude.toStringAsFixed(7)}',
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: copyCoordinates,
                              icon: const Icon(Icons.copy, size: 16),
                              label: const Text('Copy coordinates'),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Search an address or landmark above. Tap the map to place the pin, pinch to zoom, use + / −, or drag the zoom slider. Use the home button to zoom in on your selected entrance and the compass button to face north.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                Navigator.pop(
                                  context,
                                  selectedLocation,
                                );
                              },
                              icon: const Icon(Icons.check),
                              label: const Text(
                                'Confirm House Location',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
