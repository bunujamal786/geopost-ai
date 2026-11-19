import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:go_router/go_router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/google_maps_services.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/maps/google_map_views.dart';
import 'package:geopost_ai/maps/map_provider.dart';
import 'package:geopost_ai/screens/register/google_pin_screen.dart';
import 'package:geopost_ai/screens/register/reg_pin_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

const _key = 'test-google-key-not-real';

/// Records Google calls and answers like the real APIs.
class _FakeGoogle {
  final calls = <http.Request>[];
  int status = 200;
  String geocodeStatus = 'OK';

  late final client = MockClient((req) async {
    calls.add(req);
    if (status != 200) return http.Response('{}', status);
    if (req.url.path.endsWith('places:autocomplete')) {
      return http.Response(jsonEncode({
        'suggestions': [
          {'placePrediction': {'placeId': 'pid-olamathil', 'text': {'text': 'Olamathil, Mongam, Kerala'}}},
        ],
      }), 200);
    }
    if (req.url.path.startsWith('/v1/places/')) {
      return http.Response(jsonEncode({'location': {'latitude': 11.1489, 'longitude': 76.0431}}), 200);
    }
    return http.Response(jsonEncode({
      'status': geocodeStatus,
      'results': [
        {'address_components': [
          {'long_name': 'Unnamed Road', 'types': ['route']},
          {'long_name': 'Mongam', 'types': ['sublocality', 'political']},
          {'long_name': '676121', 'types': ['postal_code']},
        ]},
      ],
    }), 200);
  });

  int count(String pathPart) => calls.where((c) => c.url.path.contains(pathPart)).length;
}

class _FakeMover implements MapMover {
  final moves = <LatLng>[];
  @override
  Future<void> moveTo(LatLng point, double zoom) async => moves.add(point);
  @override
  Future<void> zoomBy(double delta) async {}
  @override
  Future<void> fitPoints(List<LatLng> points) async {}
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

void main() {
  group('GoogleMapsServices', () {
    test('autocomplete: key in header, session token, India bias', () async {
      final g = _FakeGoogle();
      final s = GoogleMapsServices(apiKey: _key, client: g.client);
      final token = s.newSessionToken();
      expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(token), isTrue);
      final list = await s.autocomplete('OLAMATHIL', token);
      final req = g.calls.single;
      expect(req.headers['X-Goog-Api-Key'], _key);
      expect(req.url.toString().contains(_key), isFalse);
      final body = jsonDecode(req.body) as Map;
      expect(body['sessionToken'], token);
      expect(body['includedRegionCodes'], ['in']);
      expect(list.single.label, 'Olamathil, Mongam, Kerala');
    });

    test('place details asks for the location field only, same session', () async {
      final g = _FakeGoogle();
      final s = GoogleMapsServices(apiKey: _key, client: g.client);
      final p = await s.placeLocation('pid-olamathil', 'tok-1');
      expect(g.calls.single.headers['X-Goog-FieldMask'], 'location');
      expect(g.calls.single.url.queryParameters['sessionToken'], 'tok-1');
      expect(p.latitude, closeTo(11.1489, 1e-9));
    });

    test('geocoding: "Unnamed Road" stays empty; area and PIN parsed', () async {
      final g = _FakeGoogle();
      final a = await GoogleMapsServices(apiKey: _key, client: g.client).reverse(const LatLng(11.1, 76.1));
      expect(a.road, isEmpty);
      expect(a.area, 'Mongam');
      expect(a.postcode, '676121');
      expect(a.chipLabel, 'Mongam');
    });

    test('rejected key is typed as denied; failures never contain the key', () async {
      final g = _FakeGoogle()..geocodeStatus = 'REQUEST_DENIED';
      final s = GoogleMapsServices(apiKey: _key, client: g.client);
      await expectLater(s.reverse(const LatLng(11.1, 76.1)),
          throwsA(isA<GoogleApiFailure>().having((e) => e.keyRejected, 'keyRejected', isTrue)));

      final offline = GoogleMapsServices(apiKey: _key, client: MockClient((_) async => throw const SocketException('x')));
      try {
        await offline.autocomplete('abc', 't');
        fail('should throw');
      } on GoogleApiFailure catch (e) {
        expect(e.kind, GoogleFailureKind.network);
        expect(e.toString().contains(_key), isFalse);
      }
      // Other geocoding failures give empty fields (registration not blocked).
      expect((await offline.reverse(const LatLng(11.1, 76.1))).isEmpty, isTrue);
    });
  });

  group('entrance picker selection and Google picker', () {
    late _FakeGoogle g;
    late _FakeMover mover;
    late ValueChanged<LatLng> move;
    late VoidCallback idle;
    bool? hybrid;

    Widget fakeMap({
      required LatLng initialCentre,
      required bool hybrid,
      required ValueChanged<LatLng> onMove,
      required VoidCallback onIdle,
      required ValueChanged<MapMover> onReady,
    }) {
      move = onMove;
      idle = onIdle;
      // ignore: prefer_function_declarations_over_variables
      final h = hybrid;
      WidgetsBinding.instance.addPostFrameCallback((_) => onReady(mover));
      return ColoredBox(key: ValueKey('fake-google-map-$h'), color: Colors.grey);
    }

    Future<DemoRegistrationRepository> openGoogle(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      g = _FakeGoogle();
      mover = _FakeMover();
      final reg = DemoRegistrationRepository(houses: DemoHouseRepository());
      final provider = MapProvider(googleKey: _key, services: GoogleMapsServices(apiKey: _key, client: g.client));
      final router = GoRouter(routes: [
        GoRoute(path: AppRoutes.regAddress, builder: (_, _) => const Text('details stand-in')),
        GoRoute(path: '/', builder: (_, _) => MapProviderSwitch(
          provider: provider,
          osm: (_) => RegPinScreen(
            registration: reg,
            locationService: LocationCaptureService(platform: _NoGps()),
            search: const DemoAddressSearch(),
            reverse: const DemoReverseGeocoder(),
          ),
          google: (_) => GooglePinScreen(
            registration: reg,
            locationService: LocationCaptureService(platform: _NoGps()),
            google: provider.google!,
            onUnavailable: provider.reject,
            mapBuilder: ({required initialCentre, required hybrid, required onMove, required onIdle, required onReady}) {
              _setHybrid(hybrid);
              return fakeMap(initialCentre: initialCentre, hybrid: hybrid, onMove: onMove, onIdle: onIdle, onReady: onReady);
            },
          ),
        )),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
      await tester.pumpAndSettle();
      return reg;
    }

    setUp(() => hybrid = null);
    _setHybridHook = (v) => hybrid = v;

    testWidgets('no key: the OSM picker (Nominatim) is used', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final router = createRouter(
        initialLocation: AppRoutes.regPin,
        session: AppSession(consentGiven: true),
        googleMapsKey: '',
        search: const DemoAddressSearch(),
        reverse: const DemoReverseGeocoder(),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
      await tester.pumpAndSettle();
      expect(find.byType(RegPinScreen), findsOneWidget);
      expect(find.byType(GooglePinScreen), findsNothing);
      expect(find.byType(TileLayer), findsOneWidget);
    });

    testWidgets('with a key: Google picker only (no OSM tiles), chip once per stop', (tester) async {
      await openGoogle(tester);
      expect(find.byType(GooglePinScreen), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing, reason: 'no mixing with OSM');

      // One session key check already ran when the screen opened.
      final base = g.count('geocode');
      expect(base, 1);
      move(const LatLng(11.1480, 76.0450));
      move(const LatLng(11.1481, 76.0451));
      await tester.pump();
      expect(g.count('geocode'), base, reason: 'not while moving');
      idle();
      await tester.pumpAndSettle();
      expect(g.count('geocode'), base + 1);
      expect(find.text('Mongam'), findsOneWidget, reason: 'chip (road unnamed)');
      idle();
      await tester.pumpAndSettle();
      expect(g.count('geocode'), base + 1, reason: 'same stop: no second lookup');
    });

    testWidgets('autocomplete is debounced; picking moves the camera and ends the session', (tester) async {
      final reg = await openGoogle(tester);
      final field = find.byType(TextField);
      await tester.enterText(field, 'Ola');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(field, 'Olam');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(field, 'Olamathil');
      await tester.pump(GooglePinScreen.searchDebounce);
      await tester.pumpAndSettle();
      expect(g.count('places:autocomplete'), 1, reason: 'debounced');
      final token = (jsonDecode(g.calls.firstWhere((c) => c.url.path.contains('autocomplete')).body) as Map)['sessionToken'];

      final pinBefore = tester.getCenter(find.byKey(const ValueKey('centre-pin')));
      await tester.tap(find.text('Olamathil, Mongam, Kerala'));
      await tester.pumpAndSettle();
      final details = g.calls.firstWhere((c) => c.url.path.startsWith('/v1/places/'));
      expect(details.url.queryParameters['sessionToken'], token);
      expect(mover.moves.single.latitude, closeTo(11.1489, 1e-9));
      expect(tester.getCenter(find.byKey(const ValueKey('centre-pin'))), pinBefore);

      // The camera reports where it settled; the resident confirms it.
      move(const LatLng(11.14895, 76.04315));
      idle();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.bySemanticsLabel('This pin marks my entrance. I placed it myself.'));
      await tester.tap(find.bySemanticsLabel('This pin marks my entrance. I placed it myself.'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirm entrance'));
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm entrance'));
      await tester.pumpAndSettle();
      expect(reg.draft.confirmedEntrance, const LatLng(11.14895, 76.04315));
      expect(find.text('details stand-in'), findsOneWidget);
    });

    testWidgets('Satellite toggles the hybrid map type', (tester) async {
      await openGoogle(tester);
      expect(hybrid, isFalse);
      await tester.tap(find.byTooltip('Satellite'));
      await tester.pumpAndSettle();
      expect(hybrid, isTrue);
      expect(find.byTooltip('Show map'), findsOneWidget);
    });

    testWidgets('key rejected by Google: falls back to the OSM picker', (tester) async {
      await openGoogle(tester);
      g.status = 403;
      move(const LatLng(11.1490, 76.0460));
      idle();
      await tester.pumpAndSettle();
      expect(find.byType(GooglePinScreen), findsNothing);
      expect(find.byType(RegPinScreen), findsOneWidget);
      expect(find.byType(TileLayer), findsOneWidget);
      expect(find.textContaining('Using the OSM map instead'), findsOneWidget);
      expect(find.textContaining(_key), findsNothing);
    });
  });
}

void Function(bool) _setHybridHook = (_) {};
void _setHybrid(bool v) => _setHybridHook(v);
