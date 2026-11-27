import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/maps/map_provider.dart';
import 'package:geopost_ai/maps/osm_tiles.dart';
import 'package:geopost_ai/screens/delivery/delivery_house_screens.dart';
import 'package:geopost_ai/screens/home/navigate_screen.dart';
import 'package:geopost_ai/screens/register/reg_pin_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// r9 item 3: "Map tiles could not load" on every OSM map screen when tiles
/// fail offline (S23 test 27 Nov 2026: blank map, no message).

enum _Net { failNow, failLater, hang, ok }

/// A fake tile server. Every tile request goes through it.
class _FakeTiles {
  _Net mode = _Net.failNow;
  int requests = 0;
  final _hanging = <Completer<http.Response>>[];

  http.Client client() => MockClient((request) async {
    requests++;
    switch (mode) {
      case _Net.failNow:
        throw http.ClientException("Failed host lookup: 'tile.openstreetmap.org'");
      case _Net.failLater:
        await Future<void>.delayed(const Duration(seconds: 2));
        throw http.ClientException('Connection closed before full header was received');
      case _Net.hang:
        final c = Completer<http.Response>();
        _hanging.add(c);
        return c.future;
      case _Net.ok:
        return http.Response.bytes(TileProvider.transparentImage, 200);
    }
  });
}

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

Widget _regPin() {
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => RegPinScreen(
        registration: DemoRegistrationRepository(houses: DemoHouseRepository()),
        locationService: LocationCaptureService(platform: _NoGps()),
        search: const DemoAddressSearch(),
        reverse: const DemoReverseGeocoder(),
        satelliteKey: '',
      ),
    ),
    GoRoute(path: AppRoutes.regAddress, builder: (_, _) => const SizedBox()),
  ]);
  return MaterialApp.router(theme: GeoTheme.light(), routerConfig: router);
}

Widget _navigate() => MaterialApp(
  theme: GeoTheme.light(),
  home: NavigateScreen(repo: DemoHouseRepository(), mapProvider: MapProvider(googleKey: '')),
);

Widget _deliveryHouse() => MaterialApp(
  theme: GeoTheme.light(),
  home: DeliveryHouseScreen(
    jobId: 'j-demo-01',
    delivery: DemoDeliveryRepository(),
    household: DemoHouseholdRepository(),
    session: AppSession(),
    openUrl: (_) async => true,
    mapProvider: MapProvider(googleKey: ''),
    calls: DemoCallService(household: DemoHouseholdRepository()),
  ),
);

final _screens = <String, Widget Function()>{
  'entrance pin': _regPin,
  'Navigate': _navigate,
  'Delivery house': _deliveryHouse,
};

Finder get _banner => find.text(OsmTiles.tilesFailedMessage);

void main() {
  late _FakeTiles net;

  setUp(() {
    // Tiles loaded in an earlier test would come from memory, not the server.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    net = _FakeTiles();
    OsmTileWatch.debugClientFactory = net.client;
    OsmTileWatch.debugCachingProvider = DisabledMapCachingProvider();
  });
  tearDown(() {
    OsmTileWatch.debugClientFactory = null;
    OsmTileWatch.debugCachingProvider = null;
  });

  FlutterExceptionHandler? previousOnError;

  Future<void> open(WidgetTester tester, Widget Function() screen) async {
    // Tiles dropped while the map settles (Delivery house fits its camera)
    // have no error listener, so flutter_map prints their load error, as it
    // did before r9. Only those prints are ignored here.
    previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.library == 'image resource service' &&
          details.exception is http.ClientException) {
        return;
      }
      previousOnError?.call(details);
    };
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(screen());
    await tester.pump();
  }

  /// Ends the test cleanly: no hanging request or timer left behind.
  Future<void> finish(WidgetTester tester) async {
    net.mode = _Net.ok;
    for (final c in net._hanging) {
      if (!c.isCompleted) c.complete(http.Response.bytes(TileProvider.transparentImage, 200));
    }
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
    FlutterError.onError = previousOnError;
  }

  for (final MapEntry(key: name, value: screen) in _screens.entries) {
    group(name, () {
      testWidgets('no network, fails at once (no DNS): message shows', (tester) async {
        net.mode = _Net.failNow;
        await open(tester, screen);
        await tester.pump(const Duration(milliseconds: 500));
        expect(net.requests, greaterThan(0));
        expect(_banner, findsOneWidget);
        await finish(tester);
      });

      testWidgets('fails after a delay: message within about 5 s', (tester) async {
        net.mode = _Net.failLater;
        await open(tester, screen);
        expect(_banner, findsNothing);
        await tester.pump(const Duration(seconds: 3));
        expect(_banner, findsOneWidget);
        await finish(tester);
      });

      testWidgets('request hangs and no tile ever loads: message at 5 s', (tester) async {
        net.mode = _Net.hang;
        await open(tester, screen);
        await tester.pump(const Duration(seconds: 4));
        expect(_banner, findsNothing, reason: 'not before the 5 s limit');
        await tester.pump(const Duration(milliseconds: 1100));
        expect(_banner, findsOneWidget);
        await finish(tester);
      });

      testWidgets('network comes back: Retry loads a tile and the message goes', (tester) async {
        net.mode = _Net.failNow;
        await open(tester, screen);
        await tester.pump(const Duration(milliseconds: 500));
        expect(_banner, findsOneWidget);

        net.mode = _Net.ok;
        final before = net.requests;
        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(net.requests, greaterThan(before), reason: 'tiles are asked again');
        expect(_banner, findsNothing);
        await tester.pump(const Duration(seconds: 10));
        expect(_banner, findsNothing, reason: 'tiles load: no message later');
        await finish(tester);
      });

      testWidgets('tiles load normally: no message', (tester) async {
        net.mode = _Net.ok;
        await open(tester, screen);
        await tester.pump(const Duration(seconds: 10));
        expect(net.requests, greaterThan(0));
        expect(_banner, findsNothing);
        await finish(tester);
      });
    });
  }

  testWidgets('entrance pin: a tile loading later hides the message by itself', (tester) async {
    net.mode = _Net.hang;
    await open(tester, _regPin);
    await tester.pump(const Duration(seconds: 6));
    expect(_banner, findsOneWidget);
    for (final c in net._hanging) {
      if (!c.isCompleted) c.complete(http.Response.bytes(TileProvider.transparentImage, 200));
    }
    await tester.pump();
    await tester.pump();
    expect(_banner, findsNothing);
    await finish(tester);
  });

  testWidgets('entrance pin offline: drag pin and Confirm still work', (tester) async {
    net.mode = _Net.failNow;
    await open(tester, _regPin);
    await tester.pump(const Duration(milliseconds: 500));
    expect(_banner, findsOneWidget);

    pinPoint() => tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.single.point;
    final before = pinPoint();
    final pin = find.byKey(const ValueKey('entrance-pin'));
    final bannerRect = tester.getRect(find.byType(TileErrorBanner));
    expect(bannerRect.overlaps(tester.getRect(pin)), isFalse, reason: 'the message never covers the pin');
    expect(bannerRect.top, greaterThanOrEqualTo(tester.getRect(find.byType(FlutterMap)).bottom),
        reason: 'in the panel, under the map');
    final gesture = await tester.startGesture(tester.getCenter(pin));
    await tester.pump(const Duration(milliseconds: 700)); // hold
    await gesture.moveBy(const Offset(50, -40));
    await tester.pump();
    await gesture.moveBy(const Offset(30, -20));
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    final dragged = pinPoint();
    expect(dragged, isNot(before));

    final tick = find.bySemanticsLabel('This pin marks my entrance. I placed it myself.');
    await tester.ensureVisible(tick);
    await tester.tap(tick);
    await tester.pump();
    final confirm = find.widgetWithText(FilledButton, 'Confirm entrance');
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Confirm entrance'), findsNothing, reason: 'moved on to About your house');
    await finish(tester);
  });

  testWidgets('entrance pin while typing: the message shows under the search bar', (tester) async {
    net.mode = _Net.failNow;
    await open(tester, _regPin);
    await tester.tap(find.byKey(const ValueKey('pin-search-field')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Confirm entrance'), findsNothing, reason: 'panel hidden while typing');
    expect(_banner, findsOneWidget);
    expect(tester.getRect(find.byType(TileErrorBanner)).top,
        greaterThan(tester.getRect(find.byKey(const ValueKey('pin-search-field'))).bottom));
    await finish(tester);
  });
}
