import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/household_repository.dart';
import 'package:geopost_ai/delivery/maps_handoff.dart';
import 'package:geopost_ai/screens/delivery/delivery_screens.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:latlong2/latlong.dart';

/// Part D: delivery partner app.

class _H {
  _H({this.opens = true, AppSession? session})
    : session = session ?? AppSession(),
      delivery = DemoDeliveryRepository(),
      household = DemoHouseholdRepository();

  final bool opens;
  final AppSession session;
  final DemoDeliveryRepository delivery;
  final DemoHouseholdRepository household;
  final List<Uri> opened = [];

  Future<void> open(WidgetTester tester, String location) async {
    final router = createRouter(
      initialLocation: location,
      session: session,
      delivery: delivery,
      household: household,
      openUrl: (uri) async {
        opened.add(uri);
        return opens;
      },
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
    await tester.pumpAndSettle();
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

final _coordinate = RegExp(r'\d{1,3}\.\d{4,}');

void _noCoordinates(WidgetTester tester) {
  for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
    expect(_coordinate.hasMatch(rt.text.toPlainText()), isFalse, reason: rt.text.toPlainText());
  }
}

void main() {
  group('maps hand-off helpers', () {
    test('Android order: google.navigation, geo:, then directions URL (driving)', () {
      final uris = directionsUris(const LatLng(11.1, 76.1), platform: TargetPlatform.android);
      expect(uris[0].scheme, 'google.navigation');
      expect(uris[0].toString(), contains('mode=d'));
      expect(uris[1].scheme, 'geo');
      expect(uris[2].host, 'www.google.com');
      expect(uris[2].queryParameters['travelmode'], 'driving');
    });

    test('iOS skips the Android-only intent', () {
      final uris = directionsUris(const LatLng(11.1, 76.1), platform: TargetPlatform.iOS);
      expect(uris.first.scheme, 'geo');
    });

    test('rounded distance and ETA', () {
      expect(roundedDistance(843), '850 m');
      expect(roundedDistance(1430), '1.4 km');
      expect(etaMinutes(843), '4 min');
      expect(etaMinutes(20), '1 min');
    });
  });

  testWidgets('scan -> check text -> match (locked houses never named) -> house', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.deliveryList);
    expect(find.text('1 done · 3 to go'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel(RegExp('^Scan parcel label')));
    expect(find.textContaining('ML Kit has no Malayalam'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Take photo'));
    expect(find.text('Check what we read'), findsOneWidget);
    expect(find.text('+91 94•••• 0873'), findsOneWidget);
    await _tap(tester, find.text('Find the house'));

    expect(find.text('We found a house'), findsOneWidget);
    expect(find.text('Strong match'), findsOneWidget);
    expect(find.text('Assigned to you'), findsOneWidget);
    expect(find.text('Rose Villa'), findsNothing);
    expect(find.text('Rosemount'), findsNothing);
    await _tap(tester, find.text('Yes, this is the house'));

    expect(find.text('GP-7K4-92M-Q31 · 850 m away · 4 min'), findsOneWidget);
    expect(find.text('Entrance confirmed by the resident'), findsOneWidget);
    _noCoordinates(tester);
  });

  testWidgets('Start navigation opens the maps app and logs it for the resident', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-01'));
    await _tap(tester, find.text('Start navigation'));
    expect(h.opened.single.scheme, 'google.navigation');
    final e = h.household.events.first;
    expect(e.kind, AccessEventKind.navigationStarted);
    expect(e.title, 'Navigation started');
    expect(_coordinate.hasMatch('${e.title} ${e.detail}'), isFalse);
    _noCoordinates(tester);
  });

  testWidgets('no maps app: stay on the in-app map, nothing logged', (tester) async {
    _phone(tester);
    final h = _H(opens: false);
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-01'));
    final before = h.household.events.length;
    await _tap(tester, find.text('Start navigation'));
    expect(h.opened, hasLength(3), reason: 'all three hand-offs tried');
    expect(find.textContaining('No maps app found'), findsOneWidget);
    expect(h.household.events.length, before);
  });

  testWidgets('resident did not consent: "Show on map" only', (tester) async {
    _phone(tester);
    await _H().open(tester, AppRoutes.deliveryHouse('j-demo-03'));
    expect(find.text('Start navigation'), findsNothing);
    expect(find.text('Show on map'), findsOneWidget);
  });

  testWidgets('resident withdrew consent in Settings: "Show on map" only', (tester) async {
    _phone(tester);
    final session = AppSession(consentGiven: false, registered: true);
    await _H(session: session).open(tester, AppRoutes.deliveryHouse('j-demo-01'));
    expect(find.text('Start navigation'), findsNothing);
    expect(find.text('Show on map'), findsOneWidget);
  });

  testWidgets('proof: 4-digit code required, then the job is done', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.proof('j-demo-01'));
    final complete = find.widgetWithText(FilledButton, 'Complete delivery');
    expect(tester.widget<FilledButton>(complete).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '4821');
    await tester.pump();
    await _tap(tester, complete);
    expect(find.text('Your deliveries'), findsOneWidget);
    expect(h.delivery.job('j-demo-01')!.status.name, 'done');
    expect(h.delivery.history.first.outcome, 'Code confirmed');
  });

  testWidgets('report a problem goes to history', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.deliveryFailed('j-demo-01'));
    await _tap(tester, find.bySemanticsLabel(RegExp('^Gate was locked')));
    await _tap(tester, find.text('Submit report'));
    expect(h.delivery.history.first.outcome, 'Gate was locked');
  });

  testWidgets('House ID lookup opens assigned houses only', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.deliveryList);
    await tester.enterText(find.byType(TextField), 'GP-AAA-BBB-CCC');
    await _tap(tester, find.byTooltip('Look up House ID'));
    expect(find.text('You can only open houses assigned to you.'), findsWidgets);
    await tester.enterText(find.byType(TextField), 'gp-3qd-71n-k28');
    await _tap(tester, find.byTooltip('Look up House ID'));
    expect(find.text('Palliyal House'), findsOneWidget);
  });

  testWidgets('typed label for an unassigned house: no match, nothing named', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.scanLabel);
    await _tap(tester, find.byTooltip('Type the address instead'));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Abdul Kareem');
    await tester.enterText(fields.at(1), 'Rose Villa');
    await tester.enterText(fields.at(2), 'Kozhithai Road');
    await tester.enterText(fields.at(3), 'Mongam 676121');
    await _tap(tester, find.text('Find the house'));
    expect(find.text('No registered house found'), findsOneWidget);
    expect(find.text('Rose Villa'), findsNothing);
  });

  testWidgets('offline: saved deliveries only; Try again returns', (tester) async {
    _phone(tester);
    final h = _H();
    h.delivery.online = false;
    await h.open(tester, AppRoutes.deliveryList);
    expect(find.text('You are offline'), findsOneWidget);
    expect(find.text('Near India Post, Olamathil'), findsNothing);
    expect(find.text('India Post, Olamathil'), findsOneWidget);
    await _tap(tester, find.text('Try again'));
    expect(find.text('Your deliveries'), findsOneWidget);
  });

  test('locked label text is a constant without house names', () {
    expect(LabelMatchScreen.lockedLabel, 'A similar house, not on your list');
  });

  final routes = [
    AppRoutes.deliveryList,
    AppRoutes.scanLabel,
    AppRoutes.labelRead,
    AppRoutes.noMatch,
    AppRoutes.deliveryHouse('j-demo-01'),
    AppRoutes.proof('j-demo-01'),
    AppRoutes.deliveryFailed('j-demo-01'),
    AppRoutes.history,
    AppRoutes.offline,
  ];
  for (final path in routes) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('$path: no overflow at 360x640, text $scale; a11y', (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final handle = tester.ensureSemantics();
        await _H().open(tester, path);
        expect(tester.takeException(), isNull);
        final scrollables = find.byType(SingleChildScrollView);
        if (scrollables.evaluate().isNotEmpty) {
          await tester.fling(scrollables.last, const Offset(0, -2000), 3000);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  }
}
