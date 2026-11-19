import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/household_repository.dart';
import 'package:geopost_ai/photos/photo_capture.dart';
import 'package:geopost_ai/screens/delivery/delivery_house_screens.dart';
import 'package:geopost_ai/screens/delivery/last_fifty_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:geopost_ai/theme/geopost_tokens.dart';

/// r5 item 6: Delivery house.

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

class _H {
  final household = DemoHouseholdRepository();
  final opened = <Uri>[];
  bool opens = true;

  Future<GoRouterLike> open(WidgetTester tester, String path, {AppSession? session}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final router = createRouter(
      initialLocation: path,
      session: session ?? AppSession.registeredDemo(),
      delivery: DemoDeliveryRepository(),
      household: household,
      camera: _Cam(),
      openUrl: (uri) async {
        opened.add(uri);
        return opens;
      },
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
    await tester.pumpAndSettle();
    return GoRouterLike(router.go);
  }
}

class GoRouterLike {
  GoRouterLike(this.go);
  final void Function(String) go;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('map with position, route line and pin; distance chip; sheet content', (tester) async {
    await _H().open(tester, AppRoutes.deliveryHouse('j-demo-01'));
    expect(find.byType(PolylineLayer), findsOneWidget, reason: 'route line');
    expect(tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers, hasLength(2));
    expect(find.text('550 m · 3 min'), findsOneWidget);
    expect(find.bySemanticsLabel('Back to deliveries'), findsOneWidget);
    expect(find.text('PARCEL · RESIDENT-CONFIRMED ENTRANCE'), findsOneWidget);
    expect(find.text('Rose Cottage'), findsOneWidget);
    expect(find.text('Blue gate with a white wall'), findsOneWidget);
    expect(find.text(LastFiftyScreen.noGatePhoto), findsOneWidget);
    expect(find.text('India Post, Olamathil'), findsOneWidget, reason: 'landmark chip');
    final start = find.widgetWithText(FilledButton, 'Start navigation');
    expect(tester.getSize(start).height, GeoSizes.mainButtonHeight);
    for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
      expect(_coordinate.hasMatch(rt.text.toPlainText()), isFalse);
    }
  });

  testWidgets('Call resident is disabled ("Coming later"); Problem opens the report', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-01'));
    final call = tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('call-resident')));
    expect(call.onPressed, isNull);
    expect(find.text(DeliveryHouseScreen.callLater), findsOneWidget);
    expect(h.opened.where((u) => u.scheme == 'tel'), isEmpty);
    await _tap(tester, find.text('Problem'));
    expect(find.text('What went wrong?'), findsOneWidget);
  });

  testWidgets('Start navigation: hand-off, access log, then Last 50 metres', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-01'));
    await _tap(tester, find.text('Start navigation'));
    expect(h.opened.single.scheme, 'google.navigation');
    expect(h.household.events.first.kind, AccessEventKind.navigationStarted);
    expect(find.text("I'm at the gate"), findsOneWidget);
  });

  testWidgets("I've arrived opens Last 50 metres", (tester) async {
    await _H().open(tester, AppRoutes.deliveryHouse('j-demo-01'));
    await _tap(tester, find.text("I've arrived"));
    expect(find.text(LastFiftyScreen.demoDistance), findsOneWidget);
  });

  testWidgets('no consent: "Show on map" only (rule unchanged)', (tester) async {
    await _H().open(tester, AppRoutes.deliveryHouse('j-demo-03'));
    expect(find.text('Start navigation'), findsNothing);
    expect(find.text('Show on map'), findsOneWidget);
  });

  testWidgets("resident's photos: gate first, then house; landmarks follow the resident", (tester) async {
    final r = await _H().open(tester, AppRoutes.photo);
    for (final t in ['Take gate photo', 'Take house photo']) {
      await _tap(tester, find.byTooltip(t));
    }
    await _tap(tester, find.bySemanticsLabel('Add Tea shop'));
    await _tap(tester, find.text('Save'));
    r.go(AppRoutes.deliveryHouse('j-demo-01'));
    await tester.pumpAndSettle();
    final gate = tester.getTopLeft(find.byKey(const ValueKey('house-gate-photo')));
    final house = tester.getTopLeft(find.byKey(const ValueKey('house-house-photo')));
    expect(gate.dx, lessThan(house.dx), reason: 'gate photo first');
    expect(find.text('Tea shop'), findsOneWidget);
  });
}
