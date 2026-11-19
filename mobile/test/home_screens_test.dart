import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/house_repository.dart';
import 'package:geopost_ai/maps/osm_tiles.dart';
import 'package:geopost_ai/screens/home/home_screen.dart';
import 'package:geopost_ai/screens/home/house_id_screen.dart';
import 'package:geopost_ai/screens/home/navigate_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:geopost_ai/theme/geopost_tokens.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

const _step4Routes = [
  AppRoutes.home,
  AppRoutes.notifications,
  AppRoutes.houseId,
  AppRoutes.share,
  AppRoutes.navigate,
  AppRoutes.photo,
];

/// Coordinate-like numbers, e.g. 11.1477 or 76.0447.
final _coordinatePattern = RegExp(r'\d{1,3}\.\d{3,}');

void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<DemoHouseRepository> _open(
  WidgetTester tester,
  String location, {
  DemoHouseRepository? repo,
  Future<bool> Function(Uri)? openUrl,
}) async {
  final house = repo ?? DemoHouseRepository();
  final router = createRouter(
    initialLocation: location,
    house: house,
    session: AppSession.registeredDemo(),
    openUrl: openUrl ?? (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(theme: GeoTheme.light(), routerConfig: router),
  );
  await tester.pumpAndSettle();
  return house;
}

/// Scrolls [finder] into view, then taps it. Test fonts are wider than
/// Inter/Newsreader, so targets can sit below the fold in widget tests.
Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// All visible text (Text, RichText) plus semantics labels.
Iterable<String> _allText(WidgetTester tester) sync* {
  for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
    yield rt.text.toPlainText();
  }
  final root = tester.semantics.find(find.byType(MaterialApp));
  final stack = [root];
  while (stack.isNotEmpty) {
    final node = stack.removeLast();
    yield node.label;
    node.visitChildren((child) {
      stack.add(child);
      return true;
    });
  }
}

void main() {
  group('demo house data', () {
    test('QR token is opaque: no ID, name, address or coordinates', () {
      final token = demoHouse.qrToken;
      expect(token, startsWith('gpt1_demo_'));
      expect(token.contains(demoHouse.houseId), isFalse);
      expect(token.toLowerCase().contains('rose'), isFalse);
      expect(token.toLowerCase().contains('mongam'), isFalse);
      expect(_coordinatePattern.hasMatch(token), isFalse);
      expect(token.contains('11.'), isFalse);
      expect(token.contains('76.'), isFalse);
    });

    test('entrance is resident-confirmed, verified means reviewed', () {
      expect(demoHouse.entranceSource, EntranceSource.residentConfirmed);
      expect(EntranceSource.residentConfirmed.label, contains('resident'));
      expect(demoHouse.reviewedByPilotTeam, isTrue);
    });

    test('landmark rules', () {
      final list = ['Blue gate'];
      expect(LandmarkRules.validate('  ', list), isNotNull);
      expect(LandmarkRules.validate('blue GATE', list), isNotNull);
      expect(LandmarkRules.validate('x' * 41, list), isNotNull);
      expect(LandmarkRules.validate('Tea shop', List.filled(6, 'a')), isNotNull);
      expect(LandmarkRules.validate('Tea shop', list), isNull);
    });

    test('Home date line and greeting', () {
      final d = DateTime(2026, 11, 17, 9);
      expect(HomeScreen.dateLine(d), 'TUESDAY, 17 NOVEMBER');
      expect(HomeScreen.greeting(d), 'Good morning');
      expect(HomeScreen.greeting(DateTime(2026, 11, 17, 14)), 'Good afternoon');
      expect(HomeScreen.greeting(DateTime(2026, 11, 17, 19)), 'Good evening');
    });
  });

  group('Home', () {
    testWidgets('shows the house, Verified meaning and tiles', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.home);
      expect(find.textContaining(', Rashid'), findsOneWidget);
      expect(find.text('Rose Cottage'), findsOneWidget);
      expect(find.text('GP-7K4-92M-Q31'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('reviewed by the pilot team, not proof of ownership')),
        findsOneWidget,
      );
      for (final tile in ['Share ID', 'Household', 'Activity', 'Navigate']) {
        expect(find.text(tile), findsWidgets, reason: tile);
      }
    });

    testWidgets('house card opens the ID card', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.home);
      await _tapVisible(tester, find.bySemanticsLabel(RegExp('^Your house')));
      expect(find.text('DIGITAL HOUSE ID'), findsOneWidget);
    });

    testWidgets('bell opens Notifications with the unread count', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.home);
      await _tapVisible(tester, find.bySemanticsLabel('Notifications, 2 unread'));
      expect(find.text('2 unread'), findsOneWidget);
    });

    testWidgets('tiles route to Share and Navigate', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.home);
      await _tapVisible(tester, find.bySemanticsLabel(RegExp('^Share ID')));
      expect(find.text('WHO IS IT FOR'), findsOneWidget);

      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.bySemanticsLabel(RegExp('^Navigate')));
      expect(find.text('Start navigation'), findsOneWidget);
    });

    testWidgets('Register another house is hidden (one house per account)', (
      tester,
    ) async {
      expect(kAllowMultipleHouses, isFalse);
      _phoneView(tester);
      await _open(tester, AppRoutes.home);
      expect(find.bySemanticsLabel('Register another house'), findsNothing);
      expect(find.text('Register another house'), findsNothing);
    });

    testWidgets('the route is kept: /register/gps?new=1 still opens GPS', (
      tester,
    ) async {
      _phoneView(tester);
      await _open(tester, '${AppRoutes.regGps}?new=1');
      expect(find.text('Take two GPS readings'), findsOneWidget);
    });

    testWidgets('with the flag on, the button shows and starts at GPS', (
      tester,
    ) async {
      _phoneView(tester);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => HomeScreen(
              repo: DemoHouseRepository(),
              allowMultipleHouses: true,
            ),
          ),
          GoRoute(path: AppRoutes.regGps, builder: (_, _) => const Text('gps stand-in')),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(theme: GeoTheme.light(), routerConfig: router),
      );
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.bySemanticsLabel('Register another house'));
      expect(find.text('gps stand-in'), findsOneWidget);
    });
  });

  group('House ID card', () {
    testWidgets('QR encodes the opaque token only', (tester) async {
      _phoneView(tester);
      final repo = await _open(tester, AppRoutes.houseId);
      expect(find.byType(HouseQr), findsOneWidget);
      expect(tester.widget<HouseQr>(find.byType(HouseQr)).token, repo.house.qrToken);
      final qr = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(qr.semanticsLabel, HouseIdScreen.qrSemanticLabel);
      expect(find.textContaining('QR holds a secure token only'), findsOneWidget);
    });

    testWidgets('copy puts only the House ID on the clipboard', (tester) async {
      _phoneView(tester);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await _open(tester, AppRoutes.houseId);
      await _tapVisible(tester, find.byTooltip('Copy Digital House ID'));
      expect(copied, 'GP-7K4-92M-Q31');
      expect(find.text('House ID copied.'), findsOneWidget);
    });

    testWidgets('More options leads to Photo and landmarks', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.houseId);
      await _tapVisible(tester, find.bySemanticsLabel('More options'));
      await tester.tap(find.text('Photo and landmarks'));
      await tester.pumpAndSettle();
      expect(find.text('Help them find you'), findsOneWidget);
    });

    testWidgets('Share securely and Navigate buttons route', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.houseId);
      await _tapVisible(tester, find.widgetWithText(FilledButton, 'Share securely'));
      expect(find.text('WHO IS IT FOR'), findsOneWidget);
      await _tapVisible(tester, find.text('Cancel'));
      await _tapVisible(tester, find.widgetWithText(OutlinedButton, 'Navigate'));
      expect(find.text('Start navigation'), findsOneWidget);
    });
  });

  group('Share securely', () {
    testWidgets('expiry follows the chosen duration', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.share);
      expect(find.textContaining('Link expires in 24 hours.'), findsOneWidget);
      await _tapVisible(tester, find.bySemanticsLabel('7 days'));
      expect(find.textContaining('Link expires in 7 days.'), findsOneWidget);
    });

    testWidgets('entrance is always included; photo needs a photo', (
      tester,
    ) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.share);
      final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
      expect(switches, hasLength(3));
      expect(switches[0].value, isTrue);
      expect(switches[0].onChanged, isNull, reason: 'entrance locked on');
      expect(switches[1].onChanged, isNotNull, reason: 'landmarks toggle');
      expect(switches[2].onChanged, isNull, reason: 'no photo yet');

      await _tapVisible(tester, find.byType(Switch).at(1));
      expect(tester.widgetList<Switch>(find.byType(Switch)).elementAt(1).value, isFalse);
    });

    testWidgets('Create secure link says demo and creates nothing', (
      tester,
    ) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.share);
      expect(find.text('DEMO'), findsOneWidget);
      await _tapVisible(tester, find.text('Create secure link'));
      expect(find.text(DemoCopy.shareNotCreated), findsOneWidget);
      expect(find.text('WHO IS IT FOR'), findsOneWidget);
    });
  });

  group('Navigate', () {
    testWidgets('uses OSM tiles lightly with visible credit', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.navigate);

      final tiles = tester.widget<TileLayer>(find.byType(TileLayer));
      expect(tiles.urlTemplate, OsmTiles.urlTemplate);
      expect(find.text(OsmTiles.attribution), findsOneWidget);

      final options = tester.widget<FlutterMap>(find.byType(FlutterMap)).options;
      expect(options.minZoom, 15);
      expect(options.maxZoom, 18);
      expect(options.interactionOptions.flags & InteractiveFlag.rotate, 0);
    });

    testWidgets('labels the entrance as resident-confirmed, never GPS', (
      tester,
    ) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.navigate);
      expect(find.text('Entrance confirmed by the resident'), findsOneWidget);
      expect(find.textContaining('GPS'), findsNothing);
      expect(find.text('Near India Post, Olamathil'), findsOneWidget);
    });

    testWidgets('Start navigation hands the entrance to the maps app', (tester) async {
      _phoneView(tester);
      final opened = <Uri>[];
      final repo = await _open(
        tester,
        AppRoutes.navigate,
        openUrl: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      await _tapVisible(tester, find.text('Start navigation'));
      expect(opened, hasLength(1), reason: 'first hand-off URI opened');
      final e = repo.house.entrance;
      expect(opened.single.toString(), contains('${e.latitude},${e.longitude}'));
      expect(find.text(NavigateScreen.noMapsApp), findsNothing);
      expect(find.textContaining(_coordinatePattern), findsNothing);
    });

    testWidgets('Start navigation with no maps app shows a short message', (tester) async {
      _phoneView(tester);
      final tried = <Uri>[];
      await _open(
        tester,
        AppRoutes.navigate,
        openUrl: (uri) async {
          tried.add(uri);
          return false;
        },
      );
      await _tapVisible(tester, find.text('Start navigation'));
      expect(tried, isNotEmpty, reason: 'every hand-off was tried');
      expect(find.text(NavigateScreen.noMapsApp), findsOneWidget);
      expect(find.text(DemoCopy.navigationUnavailable), findsNothing);
      expect(find.textContaining(_coordinatePattern), findsNothing);
    });
  });

  group('Photo and landmarks', () {
    testWidgets('remove, validate, add and save landmarks', (tester) async {
      _phoneView(tester);
      final repo = await _open(tester, AppRoutes.photo);
      expect(find.bySemanticsLabel('Remove Blue gate'), findsOneWidget);

      await _tapVisible(tester, find.bySemanticsLabel('Remove Blue gate'));
      expect(find.bySemanticsLabel('Remove Blue gate'), findsNothing);

      await _tapVisible(tester, find.byTooltip('Add landmark'));
      expect(find.text('Type a landmark first.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'india post, olamathil');
      await _tapVisible(tester, find.byTooltip('Add landmark'));
      expect(find.text('That landmark is already added.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Near the tea shop');
      await _tapVisible(tester, find.byTooltip('Add landmark'));
      expect(find.bySemanticsLabel('Remove Near the tea shop'), findsOneWidget);

      // Not saved until Save.
      expect(repo.landmarks, contains('Blue gate'));
      await _tapVisible(tester, find.text('Save'));
      expect(repo.landmarks, [
        'India Post, Olamathil',
        'Opposite the mosque',
        'Near the tea shop',
      ]);
      expect(find.text('Landmarks saved on this device only (demo).'), findsOneWidget);
    });

    // Camera: see test/photo_capture_test.dart (r4, fake picker).
  });

  group('Notifications', () {
    testWidgets('unread dots are ink (not coral); mark all read', (
      tester,
    ) async {
      _phoneView(tester);
      final repo = await _open(tester, AppRoutes.notifications);
      expect(find.text('2 unread'), findsOneWidget);

      for (final id in ['n1', 'n2']) {
        final dot = tester.widget<Container>(find.byKey(ValueKey('unread-$id')));
        final color = (dot.decoration! as BoxDecoration).color;
        expect(color, GeoColors.ink);
        expect(color, isNot(GeoColors.coral));
      }

      await _tapVisible(tester, find.text('Mark all read'));
      expect(find.text('You are all caught up.'), findsOneWidget);
      expect(repo.unreadCount, 0);
      expect(
        tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Mark all read')).onPressed,
        isNull,
      );
      expect(find.textContaining('never include coordinates'), findsOneWidget);
    });
  });

  for (final path in _step4Routes) {
    testWidgets('$path shows no coordinates as text', (tester) async {
      _phoneView(tester);
      final handle = tester.ensureSemantics();
      await _open(tester, path);
      for (final text in _allText(tester)) {
        expect(_coordinatePattern.hasMatch(text), isFalse, reason: text);
      }
      handle.dispose();
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('$path: no overflow at 360x640, text $scale; a11y', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final handle = tester.ensureSemantics();
        await _open(tester, path);
        expect(tester.takeException(), isNull);

        final scrollables = find.byType(SingleChildScrollView);
        if (scrollables.evaluate().isNotEmpty) {
          await tester.fling(scrollables.last, const Offset(0, -2000), 3000);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        // Tap targets are checked on a tall view where nothing is scrolled
        // off or half-clipped at the scroll edge (a clipped 48 px chip would
        // otherwise be measured at its visible height).
        tester.view.physicalSize = const Size(360, 3000);
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  }
}
