import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/nominatim.dart';
import 'package:geopost_ai/data/registration_repository.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/maps/photon_client.dart';
import 'package:geopost_ai/screens/register/reg_pin_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

/// r7 item 3: suggestions while typing (Photon), Search key still Nominatim.

String _photonReply(List<(String, double, double)> places) => jsonEncode({
  'type': 'FeatureCollection',
  'features': [
    for (final (name, lat, lon) in places)
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [lon, lat],
        },
        'properties': {'name': name, 'city': 'Mongam', 'state': 'Kerala'},
      },
  ],
});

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

class _CountingSearch implements AddressSearch {
  final queries = <String>[];
  @override
  Future<List<PlaceResult>> search(String query) async {
    queries.add(query);
    return const [PlaceResult(label: 'Nominatim: Olamathil', point: LatLng(11.1489, 76.0431))];
  }
}

/// Replies only when the test completes the query's completer.
class _ManualSuggest implements AddressSuggest {
  final pending = <String, Completer<List<PlaceResult>?>>{};
  @override
  Future<List<PlaceResult>?> suggest(String query) => (pending[query] = Completer()).future;
}

Finder get _field => find.byKey(const ValueKey('pin-search-field'));

LatLng _point(WidgetTester tester) =>
    tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.single.point;

Future<void> _open(WidgetTester tester, {required AddressSuggest suggest, AddressSearch? search}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final reg = DemoRegistrationRepository(houses: DemoHouseRepository());
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => RegPinScreen(
        registration: reg,
        locationService: LocationCaptureService(platform: _NoGps()),
        search: search ?? const DemoAddressSearch(),
        reverse: const DemoReverseGeocoder(),
        suggest: suggest,
      ),
    ),
    GoRoute(path: AppRoutes.regAddress, builder: (_, _) => const SizedBox()),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
  await tester.tap(_field);
  await tester.pumpAndSettle();
}

final _coordinate = RegExp(r'\d{1,3}\.\d{4,}');

void _expectNoCoordinates(WidgetTester tester) {
  for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
    final text = rt.text.toPlainText();
    expect(_coordinate.hasMatch(text), isFalse, reason: text);
  }
}

void main() {
  group('PhotonClient', () {
    test('no request under 3 characters', () async {
      var calls = 0;
      final c = PhotonClient(client: MockClient((_) async {
        calls++;
        return http.Response(_photonReply([]), 200);
      }));
      expect(await c.suggest('Ol'), isEmpty);
      expect(await c.suggest('  O  '), isEmpty);
      expect(calls, 0);
    });

    test('request: Photon /api, pilot bias, Kerala bbox, limit 5, app User-Agent', () async {
      late http.Request sent;
      final c = PhotonClient(client: MockClient((r) async {
        sent = r;
        return http.Response(_photonReply([('Olamathil Post Office', 11.1482, 76.0440)]), 200);
      }));
      final results = await c.suggest('Olamathil');
      expect(sent.url.host, 'photon.komoot.io');
      expect(sent.url.path, '/api');
      expect(sent.url.queryParameters['q'], 'Olamathil');
      expect(sent.url.queryParameters['lat'], '11.1477');
      expect(sent.url.queryParameters['lon'], '76.0447');
      expect(sent.url.queryParameters['bbox'], PhotonClient.bbox);
      expect(sent.url.queryParameters['limit'], '5');
      expect(sent.headers['User-Agent'], NominatimClient.userAgent);
      expect(results!.single.label, 'Olamathil Post Office, Mongam');
      expect(results.single.point, const LatLng(11.1482, 76.0440));
    });

    test('session cache: the same text is asked only once', () async {
      var calls = 0;
      final c = PhotonClient(client: MockClient((_) async {
        calls++;
        return http.Response(_photonReply([('Mongam', 11.14, 76.04)]), 200);
      }));
      await c.suggest('Mongam');
      await c.suggest('mongam ');
      expect(calls, 1);
    });

    test('at most 1 request per second; a replaced query is never sent', () async {
      final sent = <(String, DateTime)>[];
      final c = PhotonClient(
        minInterval: const Duration(milliseconds: 300),
        client: MockClient((r) async {
          sent.add((r.url.queryParameters['q']!, DateTime.now()));
          return http.Response(_photonReply([]), 200);
        }),
      );
      final a = c.suggest('Olam');
      final b = c.suggest('Olama');
      final d = c.suggest('Olamat');
      expect(await a, isEmpty);
      expect(await b, isNull, reason: 'replaced while waiting');
      expect(await d, isEmpty);
      expect(sent.map((s) => s.$1), ['Olam', 'Olamat']);
      expect(sent[1].$2.difference(sent[0].$2), greaterThanOrEqualTo(const Duration(milliseconds: 290)));
    });

    test('failure throws SearchFailure and never logs the typed text', () async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
      try {
        final c = PhotonClient(client: MockClient((_) async => http.Response('busy', 503)));
        await expectLater(c.suggest('Rose Cottage lane'), throwsA(isA<SearchFailure>()));
      } finally {
        debugPrint = original;
      }
      expect(logs.join('\n'), isNot(contains('Rose Cottage')));
    });
  });

  group('Entrance pin typing suggestions', () {
    testWidgets('no request under 3 characters', (tester) async {
      var calls = 0;
      await _open(tester, suggest: PhotonClient(client: MockClient((_) async {
        calls++;
        return http.Response(_photonReply([]), 200);
      })));
      await tester.enterText(_field, 'Ol');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(find.text(RegPinScreen.pressSearchHint), findsNothing);
    });

    testWidgets('one request after the 500 ms pause, then up to 5 suggestions', (tester) async {
      final queries = <String>[];
      await _open(tester, suggest: PhotonClient(client: MockClient((r) async {
        queries.add(r.url.queryParameters['q']!);
        return http.Response(
          _photonReply([
            for (var i = 1; i <= 6; i++) ('Olamathil place $i', 11.148 + i / 10000, 76.043),
          ]),
          200,
        );
      })));
      await tester.enterText(_field, 'Ola');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(_field, 'Olam');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(_field, 'Olama');
      await tester.pump(const Duration(milliseconds: 450));
      expect(queries, isEmpty, reason: 'still inside the pause');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(queries, ['Olama']);
      expect(find.byKey(const ValueKey('pin-search-results')), findsOneWidget);
      expect(find.textContaining('Olamathil place'), findsNWidgets(5));
      _expectNoCoordinates(tester);
    });

    testWidgets('an older reply arriving late is ignored', (tester) async {
      final manual = _ManualSuggest();
      await _open(tester, suggest: manual);
      await tester.enterText(_field, 'Olam');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.enterText(_field, 'Olamathil');
      await tester.pump(const Duration(milliseconds: 600));
      expect(manual.pending.keys, ['Olam', 'Olamathil']);

      manual.pending['Olamathil']!.complete(const [
        PlaceResult(label: 'Olamathil Junction', point: LatLng(11.1500, 76.0450)),
      ]);
      await tester.pumpAndSettle();
      manual.pending['Olam']!.complete(const [
        PlaceResult(label: 'Olam old reply', point: LatLng(11.1400, 76.0400)),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Olamathil Junction'), findsOneWidget);
      expect(find.text('Olam old reply'), findsNothing);
    });

    testWidgets('tapping a suggestion moves the pin and map', (tester) async {
      await _open(tester, suggest: PhotonClient(client: MockClient((_) async =>
          http.Response(_photonReply([('Olamathil Mosque', 11.1478, 76.0436)]), 200))));
      await tester.enterText(_field, 'Olamathil');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Olamathil Mosque, Mongam'));
      await tester.pumpAndSettle();
      expect(_point(tester), const LatLng(11.1478, 76.0436));
      final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(map.mapController!.camera.center, const LatLng(11.1478, 76.0436));
      _expectNoCoordinates(tester);
    });

    testWidgets('Photon failure: no popup, just "Press Search to look it up"', (tester) async {
      await _open(tester, suggest: PhotonClient(client: MockClient((_) async => http.Response('', 503))));
      await tester.enterText(_field, 'Olamathil');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.text(RegPinScreen.pressSearchHint), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    // --- r9: offline hint (S23 test 27 Nov 2026) -------------------------
    testWidgets('r9: network error at once (no DNS): hint right after the pause', (tester) async {
      await _open(tester, suggest: PhotonClient(client: MockClient((_) async =>
          throw http.ClientException("Failed host lookup: 'photon.komoot.io'"))));
      await tester.enterText(_field, 'Kxqzv road');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.text(RegPinScreen.pressSearchHint).hitTestable(), findsOneWidget);
      // stays until the text changes or Search is pressed
      await tester.pump(const Duration(seconds: 20));
      expect(find.text(RegPinScreen.pressSearchHint), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('r9: a request that hangs: hint within 10 s of the last keystroke', (tester) async {
      final never = Completer<http.Response>();
      await _open(tester, suggest: PhotonClient(client: MockClient((_) => never.future)));
      await tester.enterText(_field, 'Kxq');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(_field, 'Kxqz'); // last keystroke
      await tester.pump(const Duration(milliseconds: 500) + RegPinScreen.suggestSlow);
      expect(find.text(RegPinScreen.pressSearchHint).hitTestable(), findsOneWidget);
      expect(RegPinScreen.suggestSlow + const Duration(milliseconds: 500),
          lessThan(const Duration(seconds: 10)));
      // the client's own timeout fires later: the hint stays
      await tester.pump(const Duration(seconds: 10));
      expect(find.text(RegPinScreen.pressSearchHint), findsOneWidget);
    });

    testWidgets('r9: hint is visible above an open keyboard', (tester) async {
      await _open(tester, suggest: PhotonClient(client: MockClient((_) async =>
          throw http.ClientException('offline'))));
      tester.view.viewInsets = const FakeViewPadding(bottom: 1000); // S23 keyboard
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.enterText(_field, 'Kxqzv');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.text(RegPinScreen.pressSearchHint).hitTestable(), findsOneWidget);
      final hint = tester.getRect(find.text(RegPinScreen.pressSearchHint));
      final field = tester.getRect(_field);
      expect(hint.top, greaterThanOrEqualTo(field.bottom));
      final view = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(hint.bottom, lessThan(view.height - 1000 / tester.view.devicePixelRatio));
    });

    testWidgets('r9: a cached word does not hide a later failure for a new word', (tester) async {
      var online = true;
      await _open(tester, suggest: PhotonClient(client: MockClient((r) async {
        if (!online) throw http.ClientException('offline');
        return http.Response(_photonReply([('Olamathil Mosque', 11.1478, 76.0436)]), 200);
      })));
      await tester.enterText(_field, 'Olam');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.text('Olamathil Mosque, Mongam'), findsOneWidget);

      online = false; // airplane mode
      await tester.enterText(_field, 'Olamzq'); // new word: request fails
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text(RegPinScreen.pressSearchHint), findsOneWidget);

      await tester.enterText(_field, 'Olam'); // cached: no request, results
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.text('Olamathil Mosque, Mongam'), findsOneWidget);
      expect(find.text(RegPinScreen.pressSearchHint), findsNothing);

      await tester.enterText(_field, 'Olamxw'); // another new word
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Olamathil Mosque, Mongam'), findsNothing);
      expect(find.text(RegPinScreen.pressSearchHint), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      expect(find.text(RegPinScreen.pressSearchHint), findsOneWidget);
    });

    testWidgets('r9: Search pressed while a suggestion hangs: no hint over the results', (tester) async {
      final never = Completer<http.Response>();
      await _open(
        tester,
        suggest: PhotonClient(client: MockClient((_) => never.future)),
        search: _CountingSearch(),
      );
      await tester.enterText(_field, 'Olamathil');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('Nominatim: Olamathil'), findsOneWidget);
      expect(find.text(RegPinScreen.pressSearchHint), findsNothing);
    });

    testWidgets('the keyboard Search key still uses Nominatim', (tester) async {
      final nominatim = _CountingSearch();
      final manual = _ManualSuggest();
      await _open(tester, suggest: manual, search: nominatim);
      await tester.enterText(_field, 'Olamathil');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(nominatim.queries, ['Olamathil']);
      expect(find.text('Nominatim: Olamathil'), findsOneWidget);
      expect(manual.pending, isEmpty, reason: 'Search before the pause sends no suggestion request');
      _expectNoCoordinates(tester);
    });
  });
}
