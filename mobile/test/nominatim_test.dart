import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/nominatim.dart';
import 'package:geopost_ai/data/registration_repository.dart';
import 'package:geopost_ai/screens/register/reg_pin_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

const _searchBody = '''[
  {"lat":"11.1489","lon":"76.0431","display_name":"Olamathil, Pokkalathur - Mongam Road, Alungapatta, Malappuram, Kerala, India"},
  {"lat":"11.1500","lon":"76.0400","display_name":"Olamathil, Maniparamb, Valluvambram Junction, Kerala"}
]''';

void main() {
  group('NominatimClient', () {
    test('search sends the User-Agent and parses short labels', () async {
      http.Request? sent;
      final client = NominatimClient(
        client: MockClient((req) async {
          sent = req;
          return http.Response(_searchBody, 200);
        }),
      );
      final results = await client.search('OLAMATHIL');
      expect(sent!.url.host, 'nominatim.openstreetmap.org');
      expect(sent!.headers['User-Agent'], NominatimClient.userAgent);
      expect(results, hasLength(2));
      expect(results.first.label, 'Olamathil, Pokkalathur - Mongam Road, Alungapatta');
    });

    test('at most one request per interval; repeated queries use the cache', () async {
      final times = <DateTime>[];
      final client = NominatimClient(
        minInterval: const Duration(milliseconds: 300),
        client: MockClient((req) async {
          times.add(DateTime.now());
          return http.Response('[]', 200);
        }),
      );
      await Future.wait([client.search('a road'), client.search('b road')]);
      expect(times, hasLength(2));
      expect(times[1].difference(times[0]), greaterThanOrEqualTo(const Duration(milliseconds: 280)));
      await client.search('A ROAD');
      expect(times, hasLength(2), reason: 'cached');
    });

    test('failures are typed: rate limit, blocked, network', () async {
      Future<void> expectKind(http.Client c, SearchFailureKind kind) => expectLater(
        NominatimClient(client: c, minInterval: Duration.zero).search('x road'),
        throwsA(isA<SearchFailure>().having((e) => e.kind, 'kind', kind)),
      );
      await expectKind(MockClient((_) async => http.Response('', 429)), SearchFailureKind.rateLimited);
      await expectKind(MockClient((_) async => http.Response('', 403)), SearchFailureKind.blocked);
      await expectKind(MockClient((_) async => throw const SocketException('no route')), SearchFailureKind.network);
      await expectKind(MockClient((_) async => http.Response('not json', 200)), SearchFailureKind.badResponse);
    });

    test('reverse: no road on the map stays empty; PIN only if valid', () {
      final noRoad = NominatimClient.parseReverse({
        'address': {'city': 'Manjeri', 'postcode': '676 500', 'state': 'Kerala'},
      });
      expect(noRoad.road, isEmpty);
      expect(noRoad.area, isEmpty);
      expect(noRoad.postcode, '676500');
      expect(noRoad.chipLabel, 'Road name not on the map here');

      final full = NominatimClient.parseReverse({
        'address': {'road': 'Kozhithai Road', 'hamlet': 'Mongam', 'postcode': '67612'},
      });
      expect(full.road, 'Kozhithai Road');
      expect(full.area, 'Mongam');
      expect(full.postcode, isEmpty, reason: 'invalid PIN is not pre-filled');
    });

    test('reverse never throws; failure gives empty fields', () async {
      final client = NominatimClient(
        minInterval: Duration.zero,
        client: MockClient((_) async => throw const SocketException('offline')),
      );
      expect((await client.lookup(const LatLng(11.1, 76.1))).isEmpty, isTrue);
    });
  });

  group('entrance pin search', () {
    Future<DemoRegistrationRepository> open(WidgetTester tester, AddressSearch search) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final registration = DemoRegistrationRepository(houses: DemoHouseRepository());
      final router = createRouter(
        initialLocation: AppRoutes.regPin,
        session: AppSession(consentGiven: true),
        registration: registration,
        search: search,
        reverse: const DemoReverseGeocoder(),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
      await tester.pumpAndSettle();
      return registration;
    }

    testWidgets('typing does not search; submit does', (tester) async {
      var calls = 0;
      await open(tester, _CountingSearch(() => calls++));
      await tester.enterText(find.byType(TextField), 'OLAMATHIL');
      await tester.pump(const Duration(seconds: 2));
      expect(calls, 0, reason: 'no search-as-you-type (Nominatim policy)');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(calls, 1);
    });

    testWidgets('"No result found" and "Search failed" are separate', (tester) async {
      await open(tester, const DemoAddressSearch());
      await tester.enterText(find.byType(TextField), 'Nowhere road');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(find.text(RegPinScreen.noResult), findsOneWidget);
      expect(find.text(RegPinScreen.searchFailed), findsNothing);
    });

    testWidgets('a failing search says "Search failed. Move the map instead."', (tester) async {
      await open(tester, _FailingSearch());
      await tester.enterText(find.byType(TextField), 'OLAMATHIL');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(find.text(RegPinScreen.searchFailed), findsOneWidget);
      expect(find.text(RegPinScreen.noResult), findsNothing);
    });

    testWidgets('tapping a result moves the map under the fixed centre pin', (tester) async {
      const target = LatLng(11.1489, 76.0431);
      final reg = await open(tester, const DemoAddressSearch([PlaceResult(label: 'Olamathil, Mongam', point: target)]));
      final pinBefore = tester.getCenter(find.byKey(const ValueKey('entrance-pin')));
      await tester.enterText(find.byType(TextField), 'OLAMATHIL');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Olamathil, Mongam'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.byKey(const ValueKey('entrance-pin'))), pinBefore, reason: 'pin stays fixed');
      await tester.ensureVisible(find.bySemanticsLabel('This pin marks my entrance. I placed it myself.'));
      await tester.tap(find.bySemanticsLabel('This pin marks my entrance. I placed it myself.'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirm entrance'));
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm entrance'));
      await tester.pumpAndSettle();
      final p = reg.draft.confirmedEntrance!;
      expect(p.latitude, closeTo(target.latitude, 1e-6));
      expect(p.longitude, closeTo(target.longitude, 1e-6));
    });
  });
}

class _CountingSearch implements AddressSearch {
  _CountingSearch(this.onCall);
  final void Function() onCall;
  @override
  Future<List<PlaceResult>> search(String query) async {
    onCall();
    return const [];
  }
}

class _FailingSearch implements AddressSearch {
  @override
  Future<List<PlaceResult>> search(String query) async =>
      throw const SearchFailure(SearchFailureKind.network);
}
