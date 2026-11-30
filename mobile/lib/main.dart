import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'app/router.dart';
import 'app/session.dart';
import 'app/session_store.dart';
import 'location/location_capture.dart';
import 'maps/house_map_screen.dart' as osm_map;
import 'maps/osm_tiles.dart';
import 'theme/geopost_theme.dart';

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
