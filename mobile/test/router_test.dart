import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/main.dart';
import 'package:latlong2/latlong.dart';

const _tabRoots = {'Home', 'Main', 'Household', 'Settings'};
const _tabScreens = {
  ..._tabRoots,
  'Notifications', 'Share', 'Navigate', 'Photo', 'Member', 'AddMember',
  'Activity',
};

void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<void> _open(WidgetTester tester, String location) async {
  await tester.pumpWidget(GeoPostApp(initialLocation: location));
  await tester.pumpAndSettle();
}

void main() {
  group('route table', () {
    test('covers the 29 app screens with unique names and paths', () {
      expect(appScreens, hasLength(29));
      expect(appScreens.map((s) => s.name).toSet(), hasLength(29));
      expect(appScreens.map((s) => s.path).toSet(), hasLength(29));
      // Admin screens are a separate web entry (step 8, pending).
      expect(appScreens.any((s) => s.name.startsWith('Admin')), isFalse);
    });

    test('every design link points at a known screen', () {
      for (final spec in appScreens) {
        for (final link in spec.links) {
          expect(() => screenByName(link), returnsNormally,
              reason: '${spec.name} -> $link');
        }
      }
    });

    test('route parameters are opaque demo IDs, never coordinates', () {
      final coordinate = RegExp(r'\d+\.\d+');
      for (final spec in appScreens) {
        expect(coordinate.hasMatch(spec.path), isFalse, reason: spec.path);
      }
    });
  });

  for (final spec in appScreens) {
    testWidgets('route ${spec.path} renders ${spec.name}', (tester) async {
      _tallView(tester);
      await _open(tester, spec.path);
      expect(tester.takeException(), isNull);

      switch (spec.name) {
        case 'Welcome':
          expect(find.text('Register your home'), findsOneWidget);
        case 'Login':
          expect(find.text('Welcome home'), findsOneWidget);
        case 'Otp':
          expect(find.text('Check your messages'), findsOneWidget);
        case 'Home':
          expect(find.text('YOUR HOUSE'), findsOneWidget);
        case 'Notifications':
          expect(find.text('Mark all read'), findsOneWidget);
        case 'Main':
          expect(find.text('DIGITAL HOUSE ID'), findsOneWidget);
        case 'Share':
          expect(find.text('WHO IS IT FOR'), findsOneWidget);
        case 'Navigate':
          expect(find.text('Start navigation'), findsOneWidget);
        case 'Photo':
          expect(find.text('Help them find you'), findsOneWidget);
        case 'RegAddress':
          // Existing registration flow until build step 5.
          expect(find.text('Citizen Registration'), findsOneWidget);
          expect(find.text('Capture Initial Location'), findsOneWidget);
        default:
          expect(find.text(spec.title), findsWidgets);
          expect(find.textContaining('BUILT IN STEP ${spec.step}'), findsOneWidget);
      }

      expect(
        find.byType(NavigationBar),
        _tabScreens.contains(spec.name) ? findsOneWidget : findsNothing,
        reason: 'tab bar only on citizen tab screens',
      );
    });
  }

  testWidgets('bottom tabs switch and keep each tab stack', (tester) async {
    _tallView(tester);
    await _open(tester, AppRoutes.home);

    Future<void> tab(String label) async {
      await tester.tap(find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      ));
      await tester.pumpAndSettle();
    }

    for (final (label, marker) in [
      ('My ID', 'DIGITAL HOUSE ID'),
      ('Household', 'PLACEHOLDER · BUILT IN STEP 6'),
      ('Settings', 'PLACEHOLDER · BUILT IN STEP 6'),
      ('Home', 'YOUR HOUSE'),
    ]) {
      await tab(label);
      expect(find.text(marker), findsOneWidget, reason: label);
    }

    // Open Share inside My ID, switch away and back: Share is still shown.
    await tab('My ID');
    final share = find.widgetWithText(FilledButton, 'Share securely');
    await tester.ensureVisible(share);
    await tester.pumpAndSettle();
    await tester.tap(share);
    await tester.pumpAndSettle();
    expect(find.text('WHO IS IT FOR'), findsOneWidget);

    await tab('Home');
    await tab('My ID');
    expect(find.text('WHO IS IT FOR'), findsOneWidget);

    // Back returns to the House ID card.
    await tester.tap(find.bySemanticsLabel('Back to House ID'));
    await tester.pumpAndSettle();
    expect(find.text('DIGITAL HOUSE ID'), findsOneWidget);
  });

  testWidgets('Register your home opens the existing registration and back returns', (
    tester,
  ) async {
    _tallView(tester);
    await _open(tester, AppRoutes.welcome);
    await tester.tap(find.text('Register your home'));
    await tester.pumpAndSettle();
    expect(find.text('Citizen Registration'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Register your home'), findsOneWidget);
  });

  testWidgets('map picker still opens from registration under go_router', (
    tester,
  ) async {
    // Same viewport as widget_test.dart's registration tests.
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _open(tester, AppRoutes.regAddress);

    await tester.ensureVisible(find.text('Select or Adjust Entrance on Map'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select or Adjust Entrance on Map'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Select House Entrance'), findsOneWidget);

    // The picker returns its LatLng through the plain Navigator, as before.
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .pop(const LatLng(11.1002000, 76.1003000));
    await tester.pumpAndSettle();
    expect(find.text('Citizen Registration'), findsOneWidget);
    expect(
      find.textContaining('Resident-confirmed entrance set on the map'),
      findsOneWidget,
    );
    expect(find.textContaining('11.1002000'), findsNothing);
  });

  testWidgets('unknown route shows not-found with a way back', (tester) async {
    await _open(tester, '/no-such-page');
    expect(find.text('Page not found'), findsOneWidget);
    await tester.tap(find.text('Go to start'));
    await tester.pumpAndSettle();
    expect(find.text('Register your home'), findsOneWidget);
  });

  for (final path in [AppRoutes.home, AppRoutes.houseId, AppRoutes.deliveryList]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('$path: no overflow at 360x640, text $scale, 48 px targets', (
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
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  }
}
