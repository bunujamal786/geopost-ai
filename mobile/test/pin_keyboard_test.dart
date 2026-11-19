import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/registration_repository.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/screens/register/reg_pin_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

/// r4 (S23 bug): with the keyboard open, the bottom panel covered the search
/// bar. Now the panel hides while typing; search bar and results stay above
/// the keyboard; the panel comes back when the keyboard closes.

class _NoGps implements LocationPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => false;
  @override
  Future<LocationPermissionState> checkPermission() async => LocationPermissionState.denied;
  @override
  Future<LocationPermissionState> requestPermission() async => LocationPermissionState.denied;
  @override
  Future<LocationReading> getCurrentLocation() => throw UnimplementedError();
}

const _results = [
  PlaceResult(label: 'Olamathil, Mongam', point: LatLng(11.1489, 76.0431)),
  PlaceResult(label: 'Olamathil School Road', point: LatLng(11.1495, 76.0425)),
  PlaceResult(label: 'Olamathil Post Office', point: LatLng(11.1482, 76.0440)),
  PlaceResult(label: 'Olamathil Mosque', point: LatLng(11.1478, 76.0436)),
  PlaceResult(label: 'Olamathil Junction', point: LatLng(11.1500, 76.0450)),
];

Finder get _panelTitle => find.text('Place your entrance pin');
Finder get _field => find.byKey(const ValueKey('pin-search-field'));

LatLng _point(WidgetTester tester) =>
    tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.single.point;

Future<void> _open(WidgetTester tester, {required Size size, required double dpr}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final reg = DemoRegistrationRepository(houses: DemoHouseRepository());
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => RegPinScreen(
        registration: reg,
        locationService: LocationCaptureService(platform: _NoGps()),
        search: const DemoAddressSearch(_results),
        reverse: const DemoReverseGeocoder(),
      ),
    ),
    GoRoute(path: AppRoutes.regAddress, builder: (_, _) => const SizedBox()),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
}

void _keyboard(WidgetTester tester, double logicalHeight) {
  tester.view.viewInsets = FakeViewPadding(bottom: logicalHeight * tester.view.devicePixelRatio);
}

/// True if [f]'s rect is fully inside the visible area above the keyboard.
void _expectVisible(WidgetTester tester, Finder f, double keyboard) {
  final r = tester.getRect(f);
  final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(r.top, greaterThanOrEqualTo(0), reason: '$f top');
  expect(r.bottom, lessThanOrEqualTo(screen.height - keyboard + 0.5), reason: '$f above keyboard');
}

void main() {
  for (final (name, size, dpr, kb) in [
    ('S23 size', const Size(1440, 3088), 3.5, 330.0),
    ('small phone 360x640', const Size(360, 640), 1.0, 260.0),
  ]) {
    testWidgets('$name: keyboard open hides the panel; search bar and results stay usable', (tester) async {
      await _open(tester, size: size, dpr: dpr);
      expect(_panelTitle, findsOneWidget);

      await tester.tap(_field);
      _keyboard(tester, kb);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'no overflow');
      expect(_panelTitle, findsNothing, reason: 'panel hidden while typing');
      expect(find.text('Confirm entrance'), findsNothing);
      _expectVisible(tester, _field, kb);

      await tester.enterText(_field, 'Olamathil');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final first = find.text('Olamathil, Mongam');
      _expectVisible(tester, first, kb);
      final list = find.byKey(const ValueKey('pin-search-results'));
      _expectVisible(tester, list, kb);

      // Pick a result: keyboard closes, pin + map move, panel returns.
      await tester.tap(first);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_point(tester), const LatLng(11.1489, 76.0431));
      expect(_panelTitle, findsOneWidget, reason: 'panel back');
    });
  }

  testWidgets('small phone: the 5 results scroll inside the space above the keyboard', (tester) async {
    await _open(tester, size: const Size(360, 640), dpr: 1.0);
    await tester.tap(_field);
    _keyboard(tester, 300);
    await tester.pumpAndSettle();
    await tester.enterText(_field, 'Olamathil');
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final list = find.byKey(const ValueKey('pin-search-results'));
    _expectVisible(tester, list, 300);
    // The last result is reachable by scrolling the list.
    await tester.scrollUntilVisible(
      find.text('Olamathil Junction'),
      60,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    await tester.ensureVisible(find.text('Olamathil Junction'));
    await tester.pumpAndSettle();
    _expectVisible(tester, find.text('Olamathil Junction'), 300);
    await tester.tap(find.text('Olamathil Junction'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(_point(tester), const LatLng(11.1500, 76.0450));
  });

  testWidgets('closing the keyboard (back) while focused brings the panel back', (tester) async {
    await _open(tester, size: const Size(1080, 2400), dpr: 2.75);
    await tester.tap(_field);
    _keyboard(tester, 300);
    await tester.pumpAndSettle();
    expect(_panelTitle, findsNothing);
    tester.view.resetViewInsets(); // keyboard dismissed, focus still there
    await tester.pumpAndSettle();
    expect(_panelTitle, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('drag-pin behaviour unchanged: zoom does not move the point', (tester) async {
    await _open(tester, size: const Size(1080, 2400), dpr: 2.75);
    final before = _point(tester);
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    expect(_point(tester), before);
  });
}
