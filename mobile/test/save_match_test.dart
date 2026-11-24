import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/screens/delivery/delivery_screens.dart';
import 'package:geopost_ai/screens/delivery/delivery_widgets.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:geopost_ai/widgets/geopost_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// r6 item 4: "Save this match?" after Best match. Only the match is saved;
/// the label photo and label text are never kept, and the read text is
/// cleared whenever the partner leaves the scan flow.

class _H {
  final delivery = DemoDeliveryRepository();
  late final GoRouter router;

  Future<void> open(WidgetTester tester, String location) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    router = createRouter(
      initialLocation: location,
      session: AppSession(),
      delivery: delivery,
      openUrl: (_) async => false,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
    await tester.pumpAndSettle();
  }

  /// Today -> Scan -> shutter (demo label) -> What we read -> Best match.
  Future<void> toBestMatch(WidgetTester tester) async {
    await open(tester, AppRoutes.deliveryList);
    await _tap(tester, find.text('Scan parcel label'));
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    expect(delivery.lastLabel, isNotNull);
    await _tap(tester, find.text('Find the house'));
    expect(find.text('STRONG MATCH · 4 OF 5 CHECKS'), findsOneWidget);
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Words from the demo label that must never be written anywhere.
const _labelWords = ['Sameera', 'Mongm', '4821', 'റോസ്', 'മോങ്ങം'];

void main() {
  testWidgets('Open this house shows the "Save this match?" sheet', (tester) async {
    final h = _H();
    await h.toBestMatch(tester);
    await _tap(tester, find.text('Open this house'));
    expect(find.text(LabelMatchScreen.sheetTitle), findsOneWidget);
    expect(find.text('Rose Cottage · parcel for Sameera Rashid'), findsOneWidget);
    expect(find.text(LabelMatchScreen.sheetNote), findsOneWidget);
    expect(find.text('Save match'), findsOneWidget);
    expect(find.text("Don't save"), findsOneWidget);
    // The four checks that matched are listed in the sheet (the misread
    // area is "Close", not a match).
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('Match')), findsNWidgets(4));
    expect(find.descendant(of: sheet, matching: find.text('Area or landmark')), findsNothing);
  });

  testWidgets('Save match: Delivery house and Today show "Label checked"; label text cleared', (tester) async {
    final h = _H();
    await h.toBestMatch(tester);
    await _tap(tester, find.text('Open this house'));
    await _tap(tester, find.text('Save match'));

    expect(find.text('Delivery 1 of 6 · GP-7K4-92M-Q31'), findsOneWidget, reason: 'Delivery house is open');
    expect(find.text(LabelCheckedChip.text), findsOneWidget);
    expect(h.delivery.isLabelChecked('j-demo-01'), isTrue);
    expect(h.delivery.lastLabel, isNull);
    final saved = h.delivery.savedMatches.single;
    expect(saved.jobId, 'j-demo-01');
    expect(saved.houseKey, 'h-rose');

    h.router.go(AppRoutes.deliveryList);
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('job-j-demo-01'));
    expect(find.descendant(of: card, matching: find.text(LabelCheckedChip.text)), findsOneWidget);
    expect(find.text(LabelCheckedChip.text), findsOneWidget, reason: 'only the saved parcel');
  });

  testWidgets("Don't save: opens Delivery house, saves nothing, label text cleared", (tester) async {
    final h = _H();
    await h.toBestMatch(tester);
    await _tap(tester, find.text('Open this house'));
    await _tap(tester, find.text("Don't save"));

    expect(find.text('Delivery 1 of 6 · GP-7K4-92M-Q31'), findsOneWidget);
    expect(find.text(LabelCheckedChip.text), findsNothing);
    expect(h.delivery.isLabelChecked('j-demo-01'), isFalse);
    expect(h.delivery.savedMatches, isEmpty);
    expect(h.delivery.lastLabel, isNull);

    h.router.go(AppRoutes.deliveryList);
    await tester.pumpAndSettle();
    expect(find.text(LabelCheckedChip.text), findsNothing);
  });

  testWidgets('dismissing the sheet stays on Best match and saves nothing', (tester) async {
    final h = _H();
    await h.toBestMatch(tester);
    await _tap(tester, find.text('Open this house'));
    await tester.tapAt(const Offset(20, 20)); // outside the sheet
    await tester.pumpAndSettle();
    expect(find.text(LabelMatchScreen.sheetTitle), findsNothing);
    expect(find.text('Why this house'), findsOneWidget);
    expect(h.delivery.savedMatches, isEmpty);
  });

  testWidgets('Close camera (back to Today) clears the read text', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryList);
    await _tap(tester, find.text('Scan parcel label'));
    h.delivery.lastLabel = DemoDeliveryRepository.demoLabel;
    await _tap(tester, find.byWidgetPredicate((w) => w is GeoBackButton && w.label == 'Close camera'));
    expect(find.text('Scan parcel label'), findsOneWidget, reason: 'back on Today');
    expect(h.delivery.lastLabel, isNull);
  });

  testWidgets('phone back from Scan clears the read text', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryList);
    await _tap(tester, find.text('Scan parcel label'));
    h.delivery.lastLabel = DemoDeliveryRepository.demoLabel;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ScanLabelScreen), findsNothing);
    expect(h.delivery.lastLabel, isNull);
  });

  testWidgets('Scan again (and Back to camera) clears the read text', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryList);
    await _tap(tester, find.text('Scan parcel label'));
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    expect(h.delivery.lastLabel, isNotNull);
    await _tap(tester, find.text('Scan again'));
    expect(find.byType(ScanLabelScreen), findsOneWidget);
    expect(h.delivery.lastLabel, isNull);

    await _tap(tester, find.bySemanticsLabel('Take photo'));
    expect(h.delivery.lastLabel, isNotNull);
    await _tap(tester, find.bySemanticsLabel('Back to camera'));
    expect(h.delivery.lastLabel, isNull);
  });

  testWidgets('What we read: fields can be fixed; phone is last 4 only', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryList);
    await _tap(tester, find.text('Scan parcel label'));
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    await tester.enterText(find.byKey(const ValueKey('label-area')), 'Mongam');
    await tester.enterText(find.byKey(const ValueKey('label-phone')), '9876544821');
    await tester.pump();
    final phone = tester.widget<TextField>(find.byKey(const ValueKey('label-phone')));
    expect(phone.controller!.text.length, lessThanOrEqualTo(4), reason: 'input stops at 4 digits');
    await tester.enterText(find.byKey(const ValueKey('label-phone')), '4821');
    await _tap(tester, find.text('Find the house'));
    expect(h.delivery.lastLabel!.area, 'Mongam');
    expect(h.delivery.lastLabel!.phoneLast4, '4821');
    expect(find.text('STRONG MATCH · 5 OF 5 CHECKS'), findsOneWidget);
  });

  testWidgets('Scan says photo and label text are not kept', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.scanLabel);
    expect(find.text(ScanLabelScreen.notKept), findsOneWidget);
    // Near the shutter: just below it.
    final shutter = tester.getRect(find.bySemanticsLabel('Take photo'));
    final line = tester.getRect(find.byKey(const ValueKey('scan-not-kept')));
    expect(line.top - shutter.bottom, inInclusiveRange(0, 40));
  });

  testWidgets('no label text in logs or storage after the whole flow', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
    try {
      final h = _H();
      await h.toBestMatch(tester);
      await _tap(tester, find.text('Open this house'));
      await _tap(tester, find.text('Save match'));
    } finally {
      debugPrint = original;
    }

    for (final line in logs) {
      for (final w in _labelWords) {
        expect(line.contains(w), isFalse, reason: 'log line: $line');
      }
    }
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys()) {
      final value = '${prefs.get(key)}';
      for (final w in _labelWords) {
        expect(value.contains(w), isFalse, reason: 'shared_preferences $key');
      }
    }
  });

  test('scan-flow code never writes to storage, files or logs', () {
    for (final path in [
      'lib/screens/delivery/delivery_screens.dart',
      'lib/data/delivery_repository.dart',
      'lib/delivery/matcher.dart',
    ]) {
      final src = File(path).readAsStringSync();
      for (final banned in ['shared_preferences', 'SharedPreferences', 'dart:io', 'debugPrint', 'print(', 'developer.log']) {
        expect(src.contains(banned), isFalse, reason: '$path uses $banned');
      }
    }
  });
}
