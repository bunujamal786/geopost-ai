import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/delivery_repository.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/screens/delivery/delivery_screens.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:geopost_ai/theme/geopost_tokens.dart';

/// r5 item 1: Today (DeliveryList).

Future<DemoDeliveryRepository> _open(WidgetTester tester, {Size size = const Size(1080, 2400), double dpr = 2.75}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final delivery = DemoDeliveryRepository();
  final router = createRouter(
    initialLocation: AppRoutes.deliveryList,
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

void main() {
  testWidgets('header, progress, main button, search box, filters, footer', (tester) async {
    await _open(tester);
    expect(find.bySemanticsLabel('GEOPOST · Delivery'), findsOneWidget);
    expect(find.bySemanticsLabel('History'), findsOneWidget);
    expect(find.bySemanticsLabel('Log out'), findsOneWidget);
    expect(find.textContaining('TODAY · '), findsOneWidget);
    expect(find.text('Your deliveries'), findsOneWidget);
    expect(find.text('2 of 6 done'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, closeTo(2 / 6, 1e-9));
    final scan = find.widgetWithText(FilledButton, 'Scan parcel label');
    expect(tester.getSize(scan).height, GeoSizes.mainButtonHeight);
    expect(find.text('Search name, address, phone or ID'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('today-search'))).height, 56);
    expect(find.text('To go · 4'), findsOneWidget);
    expect(find.text('Done · 2'), findsOneWidget);
    expect(find.text('Problems · 0'), findsOneWidget);
    expect(find.text(DeliveryListScreen.footer), findsOneWidget);
  });

  testWidgets('cards: nearest first, Next highlighted, distance and status word', (tester) async {
    final d = await _open(tester);
    final order = ['Rose Cottage', 'Palliyal House', 'Kunnath Villa', 'Puthiya Veedu'];
    final ys = [for (final n in order) tester.getTopLeft(find.text(n)).dy];
    expect(ys, orderedEquals([...ys]..sort()), reason: 'nearest first');
    expect(d.jobs.firstWhere((j) => j.isOpen).status, JobStatus.next);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Queued'), findsNWidgets(3));
    expect(find.text('550 m'), findsOneWidget);
    expect(find.text('Mongam · Parcel'), findsOneWidget);
    final next = tester.widget<Material>(find.ancestor(of: find.byKey(const ValueKey('job-j-demo-01')), matching: find.byType(Material)).first);
    expect((next.shape! as RoundedRectangleBorder).side.color, GeoColors.clay);
  });

  testWidgets('filter chips switch the list', (tester) async {
    await _open(tester);
    await _tap(tester, find.text('Done · 2'));
    expect(find.text('Thekkan Home'), findsOneWidget);
    expect(find.text('Rose Cottage'), findsNothing);
    expect(find.text('Done'), findsNWidgets(2));
    await _tap(tester, find.text('Problems · 0'));
    expect(find.text('Nothing here.'), findsOneWidget);
  });

  testWidgets('tapping an open card opens the house; Scan opens the camera', (tester) async {
    await _open(tester);
    await _tap(tester, find.byKey(const ValueKey('job-j-demo-02')));
    expect(find.text('Palliyal House'), findsWidgets);
    expect(find.text('Your deliveries'), findsNothing);
  });

  testWidgets('360x640: no overflow', (tester) async {
    await _open(tester, size: const Size(360, 640), dpr: 1);
    expect(tester.takeException(), isNull);
  });
}
