import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/google_maps_services.dart';
import 'package:geopost_ai/maps/google_map_views.dart';
import 'package:geopost_ai/maps/map_provider.dart';
import 'package:geopost_ai/maps/osm_tiles.dart';
import 'package:geopost_ai/screens/delivery/delivery_house_screens.dart';
import 'package:geopost_ai/screens/home/navigate_screen.dart';
import 'package:geopost_ai/screens/register/google_pin_screen.dart';
import 'package:geopost_ai/screens/register/reg_pin_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// App-wide map provider: Google on every map screen with a key, OSM with no
/// key, and a session-wide fallback to OSM when Google rejects the key.
/// No real network: Google calls go to a MockClient.

const _key = 'test-google-key-not-real';

class _Google {
  _Google({this.denied = false});

  final bool denied;
  final calls = <http.Request>[];

  late final client = MockClient((req) async {
    calls.add(req);
    return http.Response(
      jsonEncode({'status': denied ? 'REQUEST_DENIED' : 'OK', 'results': []}),
      200,
    );
  });
}

MapProvider _provider({bool key = true, bool denied = false, _Google? google}) {
  final g = google ?? _Google(denied: denied);
  return MapProvider(
    googleKey: key ? _key : '',
    services: key ? GoogleMapsServices(apiKey: _key, client: g.client) : null,
  );
}

/// Stand-in for the real Google map (platform view) in widget tests.
Widget _fakeGoogleMarkers({required List<MapMarkerSpec> markers, required ValueChanged<MapMover> onReady}) =>
    const ColoredBox(key: ValueKey('fake-google-map'), color: Colors.grey);

Future<void> _open(WidgetTester tester, String location, MapProvider maps) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final router = createRouter(
    initialLocation: location,
    session: AppSession.registeredDemo(),
    mapProvider: maps,
    search: const DemoAddressSearch(),
    reverse: const DemoReverseGeocoder(),
    openUrl: (_) async => true,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
}

void main() {
  group('MapProvider', () {
    test('decided once at start-up: key -> Google, no key -> OSM', () {
      expect(_provider().useGoogle, isTrue);
      expect(_provider(key: false).useGoogle, isFalse);
      expect(_provider(key: false).google, isNull);
    });

    test('session key check: one request, pilot-area centre only, never a house', () async {
      final g = _Google();
      final maps = _provider(google: g);
      await maps.verifyOnce();
      await maps.verifyOnce();
      expect(g.calls, hasLength(1), reason: 'once per session');
      final latlng = g.calls.single.url.queryParameters['latlng'];
      expect(
        latlng,
        '${OsmTiles.pilotAreaCentre.latitude.toStringAsFixed(6)},${OsmTiles.pilotAreaCentre.longitude.toStringAsFixed(6)}',
      );
      final house = demoHouse.entrance;
      expect(latlng, isNot('${house.latitude.toStringAsFixed(6)},${house.longitude.toStringAsFixed(6)}'));
      expect(maps.useGoogle, isTrue);
    });

    test('rejected key: whole app switches to OSM, one message only', () async {
      final maps = _provider(denied: true);
      var notified = 0;
      maps.addListener(() => notified++);
      await maps.verifyOnce();
      expect(maps.useGoogle, isFalse);
      expect(notified, 1);
      expect(maps.takeFallbackMessage(), isTrue);
      expect(maps.takeFallbackMessage(), isFalse, reason: 'only one message');
      maps.reject();
      expect(notified, 1, reason: 'already OSM');
    });

    test('no key: no Google request is ever made', () async {
      final g = _Google();
      final maps = MapProvider(googleKey: '');
      await maps.verifyOnce();
      expect(g.calls, isEmpty);
    });
  });

  group('RegPin', () {
    testWidgets('key -> Google picker', (tester) async {
      await _open(tester, AppRoutes.regPin, _provider());
      expect(find.byType(GooglePinScreen), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing);
    });

    testWidgets('no key -> OSM picker', (tester) async {
      await _open(tester, AppRoutes.regPin, _provider(key: false));
      expect(find.byType(RegPinScreen), findsOneWidget);
      expect(find.byType(TileLayer), findsOneWidget);
    });

    testWidgets('rejected key -> OSM picker and one message', (tester) async {
      await _open(tester, AppRoutes.regPin, _provider(denied: true));
      expect(find.byType(RegPinScreen), findsOneWidget);
      expect(find.byType(GooglePinScreen), findsNothing);
      expect(find.text(MapProvider.fallbackMessage), findsOneWidget);
      expect(find.textContaining(_key), findsNothing);
    });
  });

  group('Navigate', () {
    Widget screen(MapProvider maps) => MaterialApp(
      theme: GeoTheme.light(),
      home: NavigateScreen(
        repo: DemoHouseRepository(),
        mapProvider: maps,
        googleMapBuilder: ({required markers, required onReady}) =>
            _fakeGoogleMarkers(markers: markers, onReady: onReady),
      ),
    );

    testWidgets('key -> Google map (entrance marker), no OSM tiles', (tester) async {
      await tester.pumpWidget(screen(_provider()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fake-google-map')), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing);
      expect(find.text(OsmTiles.attribution), findsNothing);
      expect(find.text('Start navigation'), findsOneWidget);
    });

    testWidgets('no key -> OSM map with OSM credit', (tester) async {
      await tester.pumpWidget(screen(_provider(key: false)));
      await tester.pumpAndSettle();
      expect(find.byType(TileLayer), findsOneWidget);
      expect(find.text(OsmTiles.attribution), findsOneWidget);
      expect(find.byKey(const ValueKey('fake-google-map')), findsNothing);
    });

    testWidgets('rejected key -> OSM map and one message', (tester) async {
      await tester.pumpWidget(screen(_provider(denied: true)));
      await tester.pumpAndSettle();
      expect(find.byType(TileLayer), findsOneWidget);
      expect(find.byKey(const ValueKey('fake-google-map')), findsNothing);
      expect(find.text(MapProvider.fallbackMessage), findsOneWidget);
    });
  });

  group('Delivery house', () {
    Widget screen(MapProvider maps) => MaterialApp(
      theme: GeoTheme.light(),
      home: DeliveryHouseScreen(
        jobId: 'j-demo-01',
        delivery: DemoDeliveryRepository(),
        household: DemoHouseholdRepository(),
        session: AppSession(),
        openUrl: (_) async => true,
        mapProvider: maps,
        calls: DemoCallService(household: DemoHouseholdRepository()),
        googleMapBuilder: ({required markers, required onReady}) =>
            _fakeGoogleMarkers(markers: markers, onReady: onReady),
      ),
    );

    testWidgets('key -> Google map; distance and ETA unchanged', (tester) async {
      await tester.pumpWidget(screen(_provider()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fake-google-map')), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing);
      expect(find.text('550 m · 3 min'), findsOneWidget);
    });

    testWidgets('no key -> OSM map', (tester) async {
      await tester.pumpWidget(screen(_provider(key: false)));
      await tester.pumpAndSettle();
      expect(find.byType(TileLayer), findsOneWidget);
      expect(find.byKey(const ValueKey('fake-google-map')), findsNothing);
    });

    testWidgets('rejected key -> OSM map and one message', (tester) async {
      await tester.pumpWidget(screen(_provider(denied: true)));
      await tester.pumpAndSettle();
      expect(find.byType(TileLayer), findsOneWidget);
      expect(find.text(MapProvider.fallbackMessage), findsOneWidget);
    });
  });
}
