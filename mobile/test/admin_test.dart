import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/data/admin_repository.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// Part E: admin verification queue and audit log (responsive, demo).

Future<DemoAdminRepository> _open(WidgetTester tester, String location, {Size size = const Size(1280, 820)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = DemoAdminRepository();
  final router = createRouter(initialLocation: location, admin: repo);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
  return repo;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('admin is clearly marked; approving means reviewed, not ownership', (tester) async {
    final repo = await _open(tester, AppRoutes.admin);
    expect(find.textContaining('ADMIN · PILOT TEAM · DEMO'), findsOneWidget);
    expect(find.textContaining('does not prove property ownership'), findsOneWidget);
    expect(find.text('Pin source'), findsOneWidget);
    expect(find.text('Resident-placed'), findsOneWidget);

    await _tap(tester, find.text('Approve as reviewed'));
    expect(repo.queue.first.state, ReviewState.approved);
    expect(repo.audit.first.action, 'Approved registration');
    expect(repo.approvedThisWeek, 19);
    expect(find.text('Approved'), findsOneWidget);
  });

  testWidgets('select another registration and ask to retake', (tester) async {
    final repo = await _open(tester, AppRoutes.admin);
    await _tap(tester, find.bySemanticsLabel(RegExp('^Thekkan Home')));
    expect(find.text('±26 m (Poor)'), findsOneWidget);
    expect(find.text('74 m'), findsOneWidget);
    await _tap(tester, find.text('Ask to retake'));
    expect(repo.queue.last.state, ReviewState.retakeRequested);
    expect(repo.audit.first.action, 'Asked to retake GPS');
  });

  testWidgets('audit log filters and never shows coordinates', (tester) async {
    await _open(tester, AppRoutes.adminAudit);
    expect(find.text('Opened entrance'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Admin actions'));
    expect(find.text('Opened entrance'), findsNothing);
    expect(find.text('Approved registration'), findsOneWidget);
    for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
      expect(RegExp(r'\d{1,3}\.\d{4,}').hasMatch(rt.text.toPlainText()), isFalse);
    }
  });

  for (final path in [AppRoutes.admin, AppRoutes.adminAudit]) {
    for (final (size, scale) in [(const Size(1280, 820), 1.0), (const Size(360, 640), 1.0), (const Size(360, 640), 1.3)]) {
      testWidgets('$path: no overflow at ${size.width.toInt()}x${size.height.toInt()}, text $scale; a11y', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final handle = tester.ensureSemantics();
        await _open(tester, path, size: size);
        expect(tester.takeException(), isNull);
        await tester.fling(find.byType(SingleChildScrollView).last, const Offset(0, -2000), 3000);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  }
}
