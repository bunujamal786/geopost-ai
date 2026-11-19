import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/delivery/parcel_search.dart';
import 'package:geopost_ai/screens/delivery/delivery_search_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r5 item 2: Search today's assigned parcels.

final _jobs = DemoDeliveryRepository().jobs;

List<String> _names(ParcelSearchResult r) => [for (final h in r.hits) h.job.houseName];

Future<void> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final router = createRouter(
    initialLocation: AppRoutes.deliveryList,
    session: AppSession(),
    delivery: DemoDeliveryRepository(),
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Search name, address, phone or ID'));
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('search-field')), text);
  await tester.pumpAndSettle();
}

void main() {
  group('searchParcels', () {
    test('name: English and Malayalam, case-insensitive, spaces ignored', () {
      expect(_names(searchParcels(_jobs, 'SAMEERA', SearchIn.name)), ['Rose Cottage']);
      expect(_names(searchParcels(_jobs, 'rose cot', SearchIn.name)), ['Rose Cottage']);
      expect(_names(searchParcels(_jobs, 'റോസ്', SearchIn.name)), ['Rose Cottage']);
      expect(searchParcels(_jobs, 'സമീറ', SearchIn.all).hits.single.matched, {MatchedOn.name});
    });

    test('address: road, area, landmark and PIN', () {
      expect(_names(searchParcels(_jobs, 'bus stop', SearchIn.address)), ['Puthiya Veedu']);
      expect(searchParcels(_jobs, 'kozhithai', SearchIn.address).hits, hasLength(2));
      expect(searchParcels(_jobs, '676121', SearchIn.all).hits, hasLength(6), reason: '6 digits = PIN');
    });

    test('House ID: dashes and spaces ignored', () {
      expect(_names(searchParcels(_jobs, 'gp 3qd71n-k28', SearchIn.houseId)), ['Palliyal House']);
      expect(searchParcels(_jobs, 'GP-3QD-71N-K28', SearchIn.all).hits.single.matched, {MatchedOn.houseId});
    });

    test('phone: last 4 digits only; longer input is refused', () {
      expect(_names(searchParcels(_jobs, '4821', SearchIn.phone)), ['Rose Cottage']);
      expect(searchParcels(_jobs, '4821', SearchIn.all).hits.single.matched, {MatchedOn.phone});
      final long = searchParcels(_jobs, '98470 14821', SearchIn.phone);
      expect(long.hits, isEmpty);
      expect(long.message, phoneTooLong);
      expect(searchParcels(_jobs, '48210', SearchIn.phone).message, phoneTooLong);
      expect(searchParcels(_jobs, '9847014821', SearchIn.all).message, phoneTooLong);
      expect(searchParcels(_jobs, 'abc', SearchIn.phone).message, phoneDigitsOnly);
    });

    test('only today\'s assigned parcels; unassigned houses never found', () {
      expect(searchParcels(_jobs, 'Rose Villa', SearchIn.all).hits, isEmpty);
      expect(searchParcels(_jobs, 'Rosemount', SearchIn.all).hits, isEmpty);
      expect(searchParcels(_jobs, '', SearchIn.all).hits, isEmpty);
    });
  });

  group('Search screen', () {
    testWidgets('focused field, chips, hint changes per chip', (tester) async {
      await _open(tester);
      final field = tester.widget<TextField>(find.byKey(const ValueKey('search-field')));
      expect(field.autofocus, isTrue);
      for (final s in SearchIn.values) {
        expect(find.text(s.label), findsOneWidget);
      }
      expect(find.text(SearchIn.all.hint), findsOneWidget);
      await tester.tap(find.text('Phone'));
      await tester.pumpAndSettle();
      expect(find.text('Type only the last 4 digits. Full numbers are never shown.'), findsOneWidget);
      await tester.tap(find.text('House ID'));
      await tester.pumpAndSettle();
      expect(find.text(SearchIn.houseId.hint), findsOneWidget);
      expect(find.text(DeliverySearchScreen.notInList), findsOneWidget);
    });

    testWidgets('results: count, matched chip, phone last 4, type; tap opens house', (tester) async {
      await _open(tester);
      await _type(tester, 'sameera');
      expect(find.text('1 PARCEL MATCHES'), findsOneWidget);
      expect(find.text('Matched: Name'), findsOneWidget);
      expect(find.text('Phone ends 4821'), findsOneWidget);
      expect(find.text('Parcel'), findsOneWidget);
      expect(find.text('Kozhithai Road, Mongam 676121'), findsOneWidget);
      await _type(tester, 'olamathil');
      expect(find.text('3 PARCELS MATCH'), findsOneWidget, reason: 'two by area, Rose Cottage by landmark');
      await _type(tester, 'sameera');
      await tester.tap(find.byKey(const ValueKey('hit-j-demo-01')));
      await tester.pumpAndSettle();
      expect(find.text('SEARCH IN'), findsNothing);
      expect(find.text('Rose Cottage'), findsWidgets);
    });

    testWidgets('phone chip: a full number shows a message and no results', (tester) async {
      await _open(tester);
      await tester.tap(find.text('Phone'));
      await tester.pumpAndSettle();
      await _type(tester, '9847014821');
      expect(find.text(phoneTooLong), findsOneWidget);
      expect(find.textContaining('PARCEL'), findsNothing);
      expect(find.textContaining('9847014821'), findsOneWidget, reason: 'only in the text field itself');
    });

    testWidgets('empty state offers "Scan the label instead"', (tester) async {
      await _open(tester);
      await _type(tester, 'zzzz');
      expect(find.text(DeliverySearchScreen.noMatch), findsOneWidget);
      await tester.tap(find.text('Scan the label instead'));
      await tester.pumpAndSettle();
      expect(find.text('SEARCH IN'), findsNothing);
    });
  });
}
