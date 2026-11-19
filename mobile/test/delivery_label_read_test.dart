import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/delivery/matcher.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:geopost_ai/theme/geopost_tokens.dart';

/// r5 item 4: What we read (LabelRead).

Future<DemoDeliveryRepository> _open(WidgetTester tester, LabelFields? label) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final delivery = DemoDeliveryRepository()..lastLabel = label;
  final router = createRouter(
    initialLocation: AppRoutes.labelRead,
    session: AppSession(),
    delivery: delivery,
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
  return delivery;
}

Finder _field(LabelField f) => find.byKey(ValueKey('label-${f.name}'));

OutlineInputBorder? _border(WidgetTester tester, LabelField f) =>
    tester.widget<TextField>(_field(f)).decoration!.enabledBorder as OutlineInputBorder?;

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('chip, title, line, five fields with High/Check and notes', (tester) async {
    await _open(tester, DemoDeliveryRepository.demoLabel);
    expect(find.text('4 of 5 clear'), findsOneWidget);
    expect(find.text('Check what we read'), findsOneWidget);
    expect(find.text('Fix only the yellow one.'), findsOneWidget);
    for (final f in LabelField.values) {
      expect(find.text(f.label), findsOneWidget);
      expect(_field(f), findsOneWidget);
    }
    expect(find.text('High'), findsNWidgets(4));
    expect(find.text('Check'), findsOneWidget);
    expect(_border(tester, LabelField.area)!.borderSide.color, GeoColors.amberFg, reason: 'Check = amber border');
    expect(_border(tester, LabelField.name), isNull);
    expect(find.text('Label says: റോസ് കോട്ടേജ്'), findsOneWidget);
    expect(find.text('Label says: മോങ്ങം'), findsOneWidget);
    expect(find.text('Find the house'), findsOneWidget);
    expect(find.text('Scan again'), findsOneWidget);
  });

  testWidgets('fixing the yellow field clears its Check', (tester) async {
    await _open(tester, DemoDeliveryRepository.demoLabel);
    await tester.enterText(_field(LabelField.area), 'Mongam');
    await tester.pumpAndSettle();
    expect(find.text('Check'), findsNothing);
    expect(find.text('Edited'), findsOneWidget);
    expect(_border(tester, LabelField.area), isNull);
    expect(find.text('Everything looks clear. Find the house.'), findsOneWidget);
  });

  testWidgets('phone field keeps only 4 digits', (tester) async {
    await _open(tester, DemoDeliveryRepository.demoLabel);
    await tester.enterText(_field(LabelField.phone), '9847014821');
    await tester.pump();
    expect(tester.widget<TextField>(_field(LabelField.phone)).controller!.text.length, lessThanOrEqualTo(4));
  });

  testWidgets('Find the house -> Best match; after fixing the area it is 5 of 5', (tester) async {
    final d = await _open(tester, DemoDeliveryRepository.demoLabel);
    await tester.enterText(_field(LabelField.area), 'Mongam');
    await _tap(tester, find.text('Find the house'));
    expect(find.text('STRONG MATCH · 5 OF 5 CHECKS'), findsOneWidget);
    expect(d.lastLabel!.area, 'Mongam');
  });

  testWidgets('typed mode: empty fields, no chips', (tester) async {
    await _open(tester, const LabelFields());
    expect(find.text('Type what the label says.'), findsOneWidget);
    expect(find.text('High'), findsNothing);
    expect(find.textContaining('of 5 clear'), findsNothing);
  });
}
