import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/house_repository.dart';
import 'package:geopost_ai/screens/home/home_screen.dart';
import 'package:geopost_ai/screens/home/home_widgets.dart';
import 'package:geopost_ai/screens/home/house_pin_animation.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:go_router/go_router.dart';

/// r4 item 7: decorative house + entrance pin animation on the Home card.

HousePinPainter _painter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(of: find.byType(HousePinAnimation), matching: find.byType(CustomPaint)),
    )
    .map((c) => c.painter)
    .whereType<HousePinPainter>()
    .single;

Future<void> _home(
  WidgetTester tester, {
  required Size size,
  required double dpr,
  bool reduceMotion = false,
  bool verified = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final house = DemoHouseRepository();
  if (!verified) {
    // A just-registered house: "Pending verification" badge.
    const h = demoHouse;
    house.registerHouse(HouseSummary(
      name: h.name,
      shortAddress: h.shortAddress,
      fullAddress: h.fullAddress,
      houseId: h.houseId,
      qrToken: h.qrToken,
      reviewedByPilotTeam: false,
      entranceSource: h.entranceSource,
      entrance: h.entrance,
      householdCount: h.householdCount,
      activeLinks: h.activeLinks,
    ));
  }
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => HomeScreen(repo: house)),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData.fromView(tester.view).copyWith(disableAnimations: reduceMotion),
      child: MaterialApp.router(theme: GeoTheme.light(), routerConfig: router),
    ),
  );
}

void main() {
  testWidgets('renders on the Your house card; pin drops onto the gate, then pulses', (tester) async {
    await _home(tester, size: const Size(1080, 2400), dpr: 2.75);
    await tester.pump();
    expect(find.byKey(const ValueKey('house-pin-animation')), findsOneWidget);
    expect(_painter(tester).drop, lessThan(1), reason: 'pin starts above the house');
    await tester.pumpAndSettle();
    expect(_painter(tester).drop, 1, reason: 'pin on the gate');
    expect(_painter(tester).pulse, 0);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_painter(tester).pulse, greaterThan(0), reason: 'gentle pulse about every 4 s');
    await tester.pumpAndSettle();
    expect(_painter(tester).pulse, 0, reason: 'idle between pulses');
  });

  testWidgets('reduce motion: final picture, nothing animates', (tester) async {
    await _home(tester, size: const Size(1080, 2400), dpr: 2.75, reduceMotion: true);
    await tester.pump();
    expect(find.byKey(const ValueKey('house-pin-animation')), findsOneWidget);
    expect(_painter(tester).drop, 1);
    expect(_painter(tester).pulse, 0);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no animation frames');
    await tester.pump(const Duration(seconds: 5));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(_painter(tester).pulse, 0);
  });

  testWidgets('hidden from screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await _home(tester, size: const Size(1080, 2400), dpr: 2.75, reduceMotion: true);
    await tester.pump();
    expect(
      find.descendant(of: find.byType(HousePinAnimation), matching: find.byType(ExcludeSemantics)),
      findsWidgets,
    );
    handle.dispose();
  });

  for (final (name, size, dpr) in [
    ('360x640', const Size(360, 640), 1.0),
    ('S23', const Size(1440, 3088), 3.5),
  ]) {
    testWidgets('$name: no overlap with the house name or the Pending badge', (tester) async {
      await _home(tester, size: size, dpr: dpr);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'no overflow');
      final anim = tester.getRect(find.byKey(const ValueKey('house-pin-animation')));
      final name = tester.getRect(find.text('Rose Cottage'));
      final badge = tester.getRect(find.byType(PendingChip));
      expect(anim.overlaps(name), isFalse, reason: 'name $name vs $anim');
      expect(anim.overlaps(badge), isFalse, reason: 'badge $badge vs $anim');
    });
  }
}
