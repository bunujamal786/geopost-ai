import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/maps/house_map_screen.dart';
import 'package:geopost_ai/maps/kml_pilot_loader.dart';
import 'package:geopost_ai/maps/osm_tiles.dart';
import 'package:latlong2/latlong.dart';

/// Part A (2026-11-18): map shows without KML, tile errors are visible,
/// pin source is labelled, GPS keeps the best reading from a short stream.

class _SinglePlatform implements LocationPlatform {
  _SinglePlatform(this.reading);

  final LocationReading reading;

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermissionState> checkPermission() async =>
      LocationPermissionState.granted;
  @override
  Future<LocationPermissionState> requestPermission() async =>
      LocationPermissionState.granted;
  @override
  Future<LocationReading> getCurrentLocation() async => reading;
}

class _StreamPlatform extends _SinglePlatform
    implements StreamingLocationPlatform {
  _StreamPlatform(this.controller, {this.precise = true})
    : super(_r(0, 999));

  final StreamController<LocationReading> controller;
  final bool precise;
  bool cancelled = false;

  @override
  Stream<LocationReading> positionStream() {
    controller.onCancel = () => cancelled = true;
    return controller.stream;
  }

  @override
  Future<bool> isPreciseLocationGranted() async => precise;

  @override
  Future<LocationReading> getCurrentLocation() =>
      throw StateError('streaming platforms must not take the first fix');
}

LocationReading _r(double offset, double accuracy) => LocationReading(
  latitude: 11.1 + offset,
  longitude: 76.1 + offset,
  accuracyMeters: accuracy,
  capturedAt: DateTime.utc(2026, 11, 18, 4, 30, 15),
);

Future<void> _openPicker(
  WidgetTester tester, {
  LocationCaptureService? service,
  Future<KmlPilotData>? pilot,
}) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: HouseMapScreen(
        initialLocation: const LatLng(11.1001, 76.1001),
        locationCaptureService: service,
        pilotDataFuture: pilot,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('best-of-stream GPS capture', () {
    LocationCaptureService service(_StreamPlatform p) => LocationCaptureService(
      platform: p,
      window: const Duration(milliseconds: 300),
    );

    test('keeps the most accurate reading, not the first', () async {
      final c = StreamController<LocationReading>();
      final p = _StreamPlatform(c);
      final future = service(p).capture();
      c
        ..add(_r(0.01, 48))
        ..add(_r(0.02, 16))
        ..add(_r(0.03, 27));
      final reading = await future;
      expect(reading.accuracyMeters, 16);
      expect(reading.latitude, closeTo(11.12, 1e-9));
      expect(p.cancelled, isTrue, reason: 'stream is stopped after capture');
    });

    test('stops early once accuracy is 10 m or better', () async {
      final c = StreamController<LocationReading>();
      final p = _StreamPlatform(c);
      final stopwatch = Stopwatch()..start();
      final future = LocationCaptureService(
        platform: p,
        window: const Duration(seconds: 15),
      ).capture();
      c
        ..add(_r(0, 30))
        ..add(_r(0, 9.5));
      final reading = await future;
      expect(reading.accuracyMeters, 9.5);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('no reading in the window keeps the timeout message', () async {
      final c = StreamController<LocationReading>();
      await expectLater(
        service(_StreamPlatform(c)).capture(),
        throwsA(
          isA<LocationCaptureException>().having(
            (e) => e.message,
            'message',
            startsWith('Timed out waiting for a GPS fix'),
          ),
        ),
      );
    });

    test('skips invalid readings in the stream', () async {
      final c = StreamController<LocationReading>();
      final future = service(_StreamPlatform(c)).capture();
      c
        ..add(_r(0, -1))
        ..add(_r(0, 22));
      expect((await future).accuracyMeters, 22);
    });

    test('approximate-only permission is reported with the fix', () async {
      final c = StreamController<LocationReading>();
      await expectLater(
        service(_StreamPlatform(c, precise: false)).capture(),
        throwsA(
          isA<LocationCaptureException>()
              .having((e) => e.failure, 'failure',
                  LocationCaptureFailure.approximateOnly)
              .having((e) => e.message, 'message',
                  contains('Use precise location')),
        ),
      );
    });

    test('describeReading shows metres, band and capture time', () {
      final text = describeReading(_r(0, 12.34));
      expect(text, startsWith('±12.3 m · Moderate (>10–20 m) · captured '));
      expect(RegExp(r'captured \d\d:\d\d:\d\d$').hasMatch(text), isTrue);
    });

    test('resident-confirmed label', () {
      expect(
        LocationVerificationStatus.residentConfirmed.label,
        'Resident-confirmed entrance',
      );
    });
  });

  group('entrance picker', () {
    testWidgets('map renders immediately even if the KML never loads', (
      tester,
    ) async {
      await _openPicker(tester, pilot: Completer<KmlPilotData>().future);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(PolygonLayer), findsNothing);
      expect(find.text(OsmTiles.attribution), findsOneWidget);
    });

    testWidgets('tiles use the app id and light zoom limits', (tester) async {
      await _openPicker(tester);
      final tiles = tester.widget<TileLayer>(find.byType(TileLayer));
      expect(tiles.urlTemplate, OsmTiles.urlTemplate);
      expect(tiles.errorTileCallback, isNotNull);
      final options = tester.widget<FlutterMap>(find.byType(FlutterMap)).options;
      expect(options.initialCenter, const LatLng(11.1001, 76.1001));
      expect(options.initialCameraFit, isNull);
      expect(options.minZoom, OsmTiles.pickerMinZoom);
      expect(options.maxZoom, OsmTiles.maxZoom);
      // FLOW.md: coordinates are never shown in the UI.
      expect(find.text('Copy coordinates'), findsNothing);
      expect(find.textContaining(RegExp(r'\d{1,3}\.\d{4,}')), findsNothing);
    });

    testWidgets('tile errors show a friendly banner; pin stays usable', (
      tester,
    ) async {
      await _openPicker(tester);
      // Simulate a failed tile load (offline / blocked).
      final tiles = tester.widget<TileLayer>(find.byType(TileLayer));
      tiles.errorTileCallback!(_FakeTile(), const SocketException('offline'), null);
      await tester.pump();
      expect(find.text(OsmTiles.tilesFailedMessage), findsOneWidget);

      final before = _pinPoint(tester);
      final rect = tester.getRect(find.byType(FlutterMap));
      await tester.tapAt(rect.center + const Offset(30, 60));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_pinPoint(tester), isNot(before));

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text(OsmTiles.tilesFailedMessage), findsNothing);
    });

    testWidgets('pilot area is opt-in and a missing KML does not break the map', (
      tester,
    ) async {
      final missing = Future<KmlPilotData>.error(
        const FileSystemException('missing'),
      )..ignore();
      await _openPicker(tester, pilot: missing);
      await tester.tap(find.byTooltip('Show pilot area'));
      await tester.pumpAndSettle();
      expect(find.textContaining('pilot area could not be loaded'), findsOneWidget);
      expect(find.byType(FlutterMap), findsOneWidget);
    });

    testWidgets('pilot area toggle shows the KML overlay when available', (
      tester,
    ) async {
      final kml = File('assets/images/maps/my area.kml').readAsStringSync();
      await _openPicker(tester, pilot: Future.value(KmlPilotLoader.parse(kml)));
      await tester.tap(find.byTooltip('Show pilot area'));
      await tester.pumpAndSettle();
      expect(find.byType(PolygonLayer), findsOneWidget);
      expect(find.byTooltip('Hide pilot area'), findsOneWidget);
    });

    testWidgets('pin source: GPS reading vs placed by hand', (tester) async {
      final service = LocationCaptureService(
        platform: _SinglePlatform(_r(0.0005, 7)),
      );
      await _openPicker(tester, service: service);
      expect(find.textContaining('Pin source: placed by hand'), findsOneWidget);

      await tester.tap(find.byTooltip('Go to my current location'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Pin source: entrance GPS reading, ±7.0 m · Good'),
        findsOneWidget,
      );
      expect(find.textContaining('Entrance GPS: ±7.0 m'), findsOneWidget);

      final rect = tester.getRect(find.byType(FlutterMap));
      await tester.tapAt(rect.center + const Offset(40, 80));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Pin source: placed by hand'), findsOneWidget);
      expect(
        find.textContaining('Last entrance GPS reading (kept separately): ±7.0 m'),
        findsOneWidget,
      );
    });
  });
}

/// Stand-in for the TileImage passed to errorTileCallback; the picker
/// ignores the tile argument.
class _FakeTile extends Fake implements TileImage {}

/// The entrance pin's position (coordinates are not shown as text).
LatLng _pinPoint(WidgetTester tester) => tester
    .widget<MarkerLayer>(find.byType(MarkerLayer))
    .markers
    .firstWhere((m) => m.key == const ValueKey<String>('selected-house-entrance'))
    .point;
