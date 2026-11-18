import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/main.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:latlong2/latlong.dart';

void main() {
  testWidgets('welcome opens the existing citizen registration form', (
    WidgetTester tester,
  ) async {
    _useTallTestViewport(tester);
    await tester.pumpWidget(const GeoPostApp());

    expect(find.text('Every home, found at the right door.'), findsOneWidget);
    await tester.tap(find.text('Register your home'));
    await tester.pumpAndSettle();

    expect(find.text('Citizen Registration'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(5));
    expect(find.text('Resident Full Name'), findsOneWidget);
    expect(find.text('Mobile Number'), findsOneWidget);
    expect(find.text('House Name / Number'), findsOneWidget);
    expect(find.text('Full Address'), findsOneWidget);
    expect(find.text('Nearby Landmark'), findsOneWidget);
    expect(find.text('Capture Initial Location'), findsOneWidget);
    expect(find.text('Capture Entrance GPS Location'), findsOneWidget);
    expect(find.text('Select or Adjust Entrance on Map'), findsOneWidget);
  });

  testWidgets('registration keeps required-field and mobile validation', (
    WidgetTester tester,
  ) async {
    _useTallTestViewport(tester);
    await tester.pumpWidget(const MaterialApp(home: RegistrationScreen()));

    await tester.ensureVisible(find.text('Review Registration'));
    await tester.tap(find.text('Review Registration'));
    await tester.pumpAndSettle();

    expect(find.text('Please enter Resident Full Name'), findsOneWidget);
    expect(
      find.text('Enter a valid 10-digit Indian mobile number'),
      findsOneWidget,
    );
    expect(find.text('Please enter House Name / Number'), findsOneWidget);
    expect(find.text('Please enter Full Address'), findsOneWidget);
    expect(find.text('Please enter Nearby Landmark'), findsOneWidget);
  });

  testWidgets('valid resident details still require a selected entrance', (
    WidgetTester tester,
  ) async {
    _useTallTestViewport(tester);
    await tester.pumpWidget(const MaterialApp(home: RegistrationScreen()));

    final fields = find.byType(TextFormField);
    final values = [
      'Alex Resident',
      '9876543210',
      'Rose Villa',
      'Pattikkad, Malappuram, Kerala',
      'Near Government School',
    ];
    for (var index = 0; index < values.length; index++) {
      await tester.ensureVisible(fields.at(index));
      await tester.enterText(fields.at(index), values[index]);
    }

    await tester.ensureVisible(find.text('Review Registration'));
    await tester.tap(find.text('Review Registration'));
    await tester.pumpAndSettle();

    expect(
      find.text('Please select and confirm your house entrance on the map.'),
      findsOneWidget,
    );
  });

  testWidgets('poor GPS accuracy is disclosed and can be retried', (
    WidgetTester tester,
  ) async {
    _useTallTestViewport(tester);
    final service = LocationCaptureService(
      platform: _QueueLocationPlatform([
        LocationReading(
          latitude: 11.1,
          longitude: 76.1,
          accuracyMeters: 35,
          capturedAt: DateTime.utc(2025, 1, 2, 3, 4),
        ),
        LocationReading(
          latitude: 11.1001,
          longitude: 76.1001,
          accuracyMeters: 8,
          capturedAt: DateTime.utc(2025, 1, 2, 3, 6),
        ),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(home: RegistrationScreen(locationCaptureService: service)),
    );

    await tester.ensureVisible(find.text('Capture Initial Location'));
    await tester.tap(find.text('Capture Initial Location'));
    await tester.pumpAndSettle();
    expect(find.textContaining('±35.0 m — Poor'), findsOneWidget);
    expect(
      find.textContaining('Poor-accuracy GPS (over 20 m) is only a location'),
      findsOneWidget,
    );
    // Poor band: the retry button says why.
    expect(find.text('Retry for better accuracy (over 20 m)'), findsOneWidget);

    await tester.tap(find.text('Retry for better accuracy (over 20 m)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('±8.0 m — Good'), findsOneWidget);
    expect(
      find.textContaining('Poor-accuracy GPS (over 20 m) is only a location'),
      findsNothing,
    );
  });

  testWidgets('GPS candidates stay separate from the confirmed entrance', (
    WidgetTester tester,
  ) async {
    _useTallTestViewport(tester);
    final initial = LocationReading(
      latitude: 11.1000000,
      longitude: 76.1000000,
      accuracyMeters: 4,
      capturedAt: DateTime.utc(2025, 1, 2, 3, 4),
    );
    final entrance = LocationReading(
      latitude: 11.1001000,
      longitude: 76.1001000,
      accuracyMeters: 12,
      capturedAt: DateTime.utc(2025, 1, 2, 3, 8),
    );
    final service = LocationCaptureService(
      platform: _QueueLocationPlatform([initial, entrance]),
    );
    await tester.pumpWidget(
      MaterialApp(home: RegistrationScreen(locationCaptureService: service)),
    );

    final fields = find.byType(TextFormField);
    final values = [
      'Alex Resident',
      '9876543210',
      'Rose Villa',
      'Pattikkad, Malappuram, Kerala',
      'Near Government School',
    ];
    for (var index = 0; index < values.length; index++) {
      await tester.ensureVisible(fields.at(index));
      await tester.enterText(fields.at(index), values[index]);
    }

    await tester.ensureVisible(find.text('Capture Initial Location'));
    await tester.tap(find.text('Capture Initial Location'));
    await tester.pumpAndSettle();
    // FLOW.md: coordinates are never shown in the UI.
    expect(find.textContaining('11.1000000'), findsNothing);
    expect(find.textContaining('Location saved (not shown'), findsOneWidget);
    expect(find.textContaining('±4.0 m — Excellent'), findsOneWidget);

    await tester.ensureVisible(find.text('Capture Entrance GPS Location'));
    await tester.tap(find.text('Capture Entrance GPS Location'));
    await tester.pumpAndSettle();
    expect(find.textContaining('11.1001000'), findsNothing);
    expect(find.textContaining('Location saved (not shown'), findsNWidgets(2));
    expect(find.textContaining('±12.0 m — Moderate'), findsOneWidget);

    await tester.ensureVisible(find.text('Select or Adjust Entrance on Map'));
    await tester.tap(find.text('Select or Adjust Entrance on Map'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Select House Entrance'), findsOneWidget);

    // This checks the registration result contract. The actual flutter_map
    // tap-and-confirm UI is covered by house_map_screen_test.dart.
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pop(const LatLng(11.1002000, 76.1003000));
    await tester.pumpAndSettle();
    expect(find.textContaining('11.1002000'), findsNothing);
    expect(
      find.textContaining('Resident-confirmed entrance set on the map'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('Review Registration'));
    await tester.tap(find.text('Review Registration'));
    await tester.pumpAndSettle();
    expect(find.text('Review Registration & Entrance'), findsOneWidget);
    expect(find.textContaining('Accuracy: ±4.0 m (Excellent)'), findsOneWidget);
    expect(find.textContaining('Accuracy: ±12.0 m (Moderate)'), findsOneWidget);
    expect(
      find.textContaining('Distance between captured points'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('Captured:'),
      ),
      findsNWidgets(2),
    );
    expect(
      find.textContaining('Final resident-confirmed entrance'),
      findsOneWidget,
    );
    expect(
      find.textContaining('not independent verification or proof of ownership'),
      findsOneWidget,
    );
    expect(find.text('Confirm Registration'), findsOneWidget);

    await tester.tap(find.text('Confirm Registration'));
    await tester.pumpAndSettle();
    expect(find.text('Review Registration & Entrance'), findsNothing);
    expect(find.text('Citizen Registration'), findsOneWidget);
  });
}

void _useTallTestViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

class _QueueLocationPlatform implements LocationPlatform {
  _QueueLocationPlatform(this.readings);

  final List<LocationReading> readings;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermissionState> checkPermission() async =>
      LocationPermissionState.granted;

  @override
  Future<LocationPermissionState> requestPermission() async =>
      LocationPermissionState.granted;

  @override
  Future<LocationReading> getCurrentLocation() async => readings.removeAt(0);
}
