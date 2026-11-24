import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/delivery/matcher.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:geopost_ai/theme/geopost_tokens.dart';

/// r5 item 5: Best match screen.

Future<void> _open(WidgetTester tester, LabelFields label) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final delivery = DemoDeliveryRepository()..lastLabel = label;
  final router = createRouter(
    initialLocation: AppRoutes.labelMatch,
    session: AppSession(),
    delivery: delivery,
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('strong match: band line, house, ID, distance, bar, 5 checks, also possible', (tester) async {
    await _open(tester, DemoDeliveryRepository.demoLabel);
    expect(find.text('STRONG MATCH · 4 OF 5 CHECKS'), findsOneWidget);
    expect(find.text('Rose Cottage'), findsOneWidget);
    expect(find.text('GP-7K4-92M-Q31 · 550 m'), findsOneWidget);
    expect(find.byKey(const ValueKey('match-bar')), findsOneWidget);
    expect(find.text('Why this house'), findsOneWidget);
    for (final c in Check.values) {
      expect(find.text(c.label), findsOneWidget);
    }
    expect(find.text('Match'), findsNWidgets(4));
    expect(find.text('Close'), findsOneWidget, reason: 'the misread area');
    expect(find.text('ALSO POSSIBLE'), findsOneWidget);
    expect(find.textContaining(' of 5'), findsOneWidget);
    final open = find.widgetWithText(FilledButton, 'Open this house');
    expect(tester.getSize(open).height, GeoSizes.mainButtonHeight);
    expect(find.text('Not this house'), findsOneWidget);
  });

  testWidgets('maybe band shows MAYBE', (tester) async {
    await _open(tester, const LabelFields(house: 'Rose Cottage', pin: '676121'));
    expect(find.text('MAYBE · 2 OF 5 CHECKS'), findsOneWidget);
  });

  testWidgets('Open this house -> Delivery house; Not this house -> NoMatch', (tester) async {
    await _open(tester, DemoDeliveryRepository.demoLabel);
    await _tap(tester, find.text('Not this house'));
    expect(find.text('No registered house found'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Back to matches'));
    await _tap(tester, find.text('Open this house'));
    // r6: "Save this match?" sheet first; either button opens the house.
    await _tap(tester, find.text("Don't save"));
    expect(find.text('Rose Cottage'), findsWidgets);
    expect(find.text('Why this house'), findsNothing);
  });

  testWidgets('no match: says so, no house named', (tester) async {
    await _open(tester, const LabelFields(house: 'Rose Villa', pin: '679329'));
    expect(find.textContaining('NO MATCH'), findsOneWidget);
    expect(find.text('Rose Villa'), findsNothing);
    expect(find.text('Open this house'), findsNothing);
  });
}
