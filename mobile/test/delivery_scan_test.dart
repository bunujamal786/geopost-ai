import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/delivery/parcel_search.dart';
import 'package:geopost_ai/screens/delivery/delivery_screens.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r5 item 3: Scan (dark camera screen, demo label reading).

Future<DemoDeliveryRepository> _open(WidgetTester tester, {Size size = const Size(1080, 2400), double dpr = 2.75}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final delivery = DemoDeliveryRepository();
  final router = createRouter(
    initialLocation: AppRoutes.scanLabel,
    session: AppSession(),
    delivery: delivery,
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
  return delivery;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

bool _switch(WidgetTester tester, int i) => tester.widgetList<Switch>(find.byType(Switch)).elementAt(i).value;

void main() {
  testWidgets('toggles (Auto-capture on), field boxes, status chip, bottom actions, notes', (tester) async {
    await _open(tester);
    expect(find.text('Auto-capture'), findsOneWidget);
    expect(find.text('Many parcels'), findsOneWidget);
    expect(_switch(tester, 0), isTrue, reason: 'Auto-capture on by default');
    expect(_switch(tester, 1), isFalse);
    for (final l in ['NAME', 'HOUSE', 'AREA', 'PIN', 'PHONE']) {
      expect(find.text(l), findsOneWidget);
    }
    expect(find.text('Read'), findsNWidgets(4));
    expect(find.text('Check'), findsOneWidget);
    expect(find.text('4 of 5 found · hold steady'), findsOneWidget);
    expect(find.text('•••• 4821'), findsOneWidget, reason: 'last 4 only');
    expect(find.bySemanticsLabel('Type or search'), findsOneWidget);
    expect(find.bySemanticsLabel('Take photo'), findsOneWidget);
    expect(find.bySemanticsLabel('Scan House ID QR'), findsOneWidget);
    expect(find.text(ScanLabelScreen.note), findsOneWidget);
    expect(find.text(ScanLabelScreen.demoNote), findsOneWidget);
  });

  testWidgets('Many parcels: shutter counts and stays ("n scanned · keep going")', (tester) async {
    await _open(tester);
    await _tap(tester, find.text('Many parcels'));
    expect(_switch(tester, 1), isTrue);
    expect(find.text('0 scanned · keep going'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    expect(find.text('3 scanned · keep going'), findsOneWidget);
    expect(find.text('Check what we read'), findsOneWidget, reason: 'still on Scan');
    await _tap(tester, find.text('Check what we read'));
    expect(find.text('4 of 5 clear'), findsOneWidget);
  });

  testWidgets('auto-capture off changes the hint', (tester) async {
    await _open(tester);
    await _tap(tester, find.text('Auto-capture'));
    expect(find.text('Tap the shutter to take the photo.'), findsOneWidget);
  });

  testWidgets('shutter -> What we read with the demo label', (tester) async {
    final d = await _open(tester);
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    expect(find.text('Check what we read'), findsOneWidget);
    expect(d.lastLabel, same(DemoDeliveryRepository.demoLabel));
  });

  testWidgets('Type or search -> Search; QR -> short message + Search by House ID', (tester) async {
    await _open(tester);
    await _tap(tester, find.bySemanticsLabel('Type or search'));
    expect(find.text('SEARCH IN'), findsOneWidget);
    expect(find.text(SearchIn.all.hint), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Back to deliveries'));
    await _tap(tester, find.bySemanticsLabel('Scan House ID QR'));
    expect(find.text(ScanLabelScreen.qrDemo), findsOneWidget);
    expect(find.text(SearchIn.houseId.hint), findsOneWidget);
  });

  testWidgets('360x640: no overflow', (tester) async {
    await _open(tester, size: const Size(360, 640), dpr: 1);
    expect(tester.takeException(), isNull);
  });
}
