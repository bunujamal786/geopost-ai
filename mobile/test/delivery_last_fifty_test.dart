import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/photos/photo_capture.dart';
import 'package:geopost_ai/screens/delivery/last_fifty_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r5 item 7: Last 50 metres.

final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _Cam implements PhotoCapture {
  @override
  Future<PhotoResult> take({PhotoSource source = PhotoSource.camera}) async => PhotoTaken(_png);
}

final _coordinate = RegExp(r'\d{1,3}\.\d{4,}');

Future<void> _open(WidgetTester tester, String path, {bool withPhotos = false}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final router = createRouter(
    initialLocation: withPhotos ? AppRoutes.photo : path,
    session: AppSession.registeredDemo(),
    delivery: DemoDeliveryRepository(),
    camera: _Cam(),
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
  if (withPhotos) {
    // The resident adds gate + house photos this session (same phone demo).
    for (final t in ['Take gate photo', 'Take house photo']) {
      await tester.ensureVisible(find.byTooltip(t));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(t));
      await tester.pumpAndSettle();
    }
    router.go(path);
    await tester.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('big distance, gate side, notes, buttons; white background; no coordinates', (tester) async {
    await _open(tester, AppRoutes.lastFifty('j-demo-01'));
    expect(find.text(LastFiftyScreen.demoDistance), findsOneWidget);
    expect(find.text('Gate on your left'), findsOneWidget);
    expect(find.text(LastFiftyScreen.demoNote), findsOneWidget);
    expect(find.text('Blue gate with a white wall'), findsOneWidget);
    expect(find.text('Ring the bell by the mango tree'), findsOneWidget);
    expect(find.text(LastFiftyScreen.noGatePhoto), findsOneWidget);
    expect(find.text("I'm at the gate"), findsOneWidget);
    expect(find.text("Can't find it"), findsOneWidget);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, Colors.white);
    for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
      expect(_coordinate.hasMatch(rt.text.toPlainText()), isFalse);
    }
  });

  testWidgets("shows the resident's gate photo large and the house photo small", (tester) async {
    await _open(tester, AppRoutes.lastFifty('j-demo-01'), withPhotos: true);
    expect(find.byKey(const ValueKey('last50-gate')), findsOneWidget);
    expect(find.byKey(const ValueKey('last50-house')), findsOneWidget);
    final gate = tester.getSize(find.byKey(const ValueKey('last50-gate')));
    final house = tester.getSize(find.byKey(const ValueKey('last50-house')));
    expect(gate.width, greaterThan(house.width * 2));
  });

  testWidgets("I'm at the gate -> Proof; Can't find it -> problem report", (tester) async {
    await _open(tester, AppRoutes.lastFifty('j-demo-01'));
    await _tap(tester, find.text("I'm at the gate"));
    expect(find.text('Confirm the handover'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Back to house'));
    await _tap(tester, find.text("Can't find it"));
    expect(find.text('What went wrong?'), findsOneWidget);
  });

  testWidgets('a done parcel does not open (access ended)', (tester) async {
    await _open(tester, AppRoutes.lastFifty('j-demo-04'));
    expect(find.text('This delivery is not open on your list.'), findsOneWidget);
  });
}
