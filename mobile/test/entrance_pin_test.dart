import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/screens/register/reg_pin_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

/// r3: the OSM entrance pin is a marker ON the map. Zoom and pan never move
/// the point; only holding and dragging the pin does (plus My location and
/// search results). Confirm saves the pin's point.

class _OneReading implements LocationPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermissionState> checkPermission() async => LocationPermissionState.granted;
  @override
  Future<LocationPermissionState> requestPermission() async => LocationPermissionState.granted;
  @override
  Future<LocationReading> getCurrentLocation() async => LocationReading(
    latitude: 11.1460,
    longitude: 76.0460,
    accuracyMeters: 6,
    capturedAt: DateTime(2026, 11, 19, 10),
  );
}

late DemoRegistrationRepository _reg;

Future<void> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  _reg = DemoRegistrationRepository(houses: DemoHouseRepository());
  _reg.update((d) => d.entranceReading = LocationReading(
    latitude: 11.1474,
    longitude: 76.0450,
    accuracyMeters: 5,
    capturedAt: DateTime(2026, 11, 19, 9),
  ));
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => RegPinScreen(
        registration: _reg,
        locationService: LocationCaptureService(platform: _OneReading()),
        search: const DemoAddressSearch(),
        reverse: const DemoReverseGeocoder(),
      ),
    ),
    GoRoute(path: AppRoutes.regAddress, builder: (_, _) => const Text('details stand-in')),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
}

/// The pin's point (never shown as text in the app).
LatLng _point(WidgetTester tester) =>
    tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.single.point;

Finder get _pin => find.byKey(const ValueKey('entrance-pin'));

Future<void> _confirm(WidgetTester tester) async {
  final tick = find.bySemanticsLabel('This pin marks my entrance. I placed it myself.');
  await tester.ensureVisible(tick);
  await tester.tap(tick);
  await tester.pumpAndSettle();
  final button = find.widgetWithText(FilledButton, 'Confirm entrance');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('starts at the GPS reading, with the new hint', (tester) async {
    await _open(tester);
    expect(_point(tester), const LatLng(11.1474, 76.0450));
    expect(find.text('Hold and drag the pin to your gate.'), findsOneWidget);
  });

  testWidgets('zoom buttons do not change the point', (tester) async {
    await _open(tester);
    final before = _point(tester);
    for (final b in ['Zoom in', 'Zoom out', 'Zoom out', 'Zoom in']) {
      await tester.tap(find.byTooltip(b));
      await tester.pumpAndSettle();
    }
    expect(_point(tester), before);
  });

  testWidgets('pinch zoom does not change the point', (tester) async {
    await _open(tester);
    final before = _point(tester);
    final centre = tester.getCenter(find.byType(FlutterMap));
    final a = await tester.startGesture(centre + const Offset(-40, 80));
    final b = await tester.startGesture(centre + const Offset(40, 80));
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(-15, 0));
      await b.moveBy(const Offset(15, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(_point(tester), before);
  });

  testWidgets('panning the map does not change the point', (tester) async {
    await _open(tester);
    final before = _point(tester);
    final pinScreenBefore = tester.getCenter(_pin);
    await tester.drag(find.byType(FlutterMap), const Offset(-120, 60), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(_point(tester), before);
    expect(tester.getCenter(_pin), isNot(pinScreenBefore), reason: 'the map moved, not the point');
  });

  testWidgets('a quick swipe starting on the pin pans the map, not the pin', (tester) async {
    await _open(tester);
    final before = _point(tester);
    await tester.dragFrom(tester.getCenter(_pin), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(_point(tester), before);
  });

  testWidgets('hold and drag the pin changes the point; Confirm saves it', (tester) async {
    await _open(tester);
    final before = _point(tester);
    final g = await tester.startGesture(tester.getCenter(_pin));
    await tester.pump(const Duration(milliseconds: 700)); // hold
    await g.moveBy(const Offset(50, -40));
    await tester.pump();
    await g.moveBy(const Offset(30, -20));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    final after = _point(tester);
    expect(after, isNot(before));
    expect(after.latitude, greaterThan(before.latitude), reason: 'dragged up = north');
    expect(after.longitude, greaterThan(before.longitude), reason: 'dragged right = east');

    // Pan the map afterwards: Confirm still saves the pin's point.
    await tester.drag(find.byType(FlutterMap), const Offset(-100, 0), warnIfMissed: false);
    await tester.pumpAndSettle();
    await _confirm(tester);
    expect(_reg.draft.confirmedEntrance, after);
    expect(find.text('details stand-in'), findsOneWidget);
  });

  testWidgets('My location moves the pin to the reading', (tester) async {
    await _open(tester);
    await tester.tap(find.byTooltip('Centre on my location'));
    await tester.pumpAndSettle();
    expect(_point(tester), const LatLng(11.1460, 76.0460));
  });

  test('the hint matches the owner text', () {
    expect(RegPinScreen.dragHint, 'Hold and drag the pin to your gate.');
  });
}
