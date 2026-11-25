import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/main.dart';

const _tabRoots = {'Home', 'Main', 'Household', 'Settings'};
const _tabScreens = {
  ..._tabRoots,
  'Notifications', 'Share', 'Navigate', 'Photo', 'Member', 'AddMember',
  'Activity', 'Language', 'ReportWrong', 'Profile', 'ChangePassword',
};

void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

/// Tab routes need a registered session (FLOW.md); HomeNew needs an
/// unregistered one.
Future<void> _open(
  WidgetTester tester,
  String location, {
  bool registered = true,
}) async {
  await tester.pumpWidget(
    GeoPostApp(
      initialLocation: location,
      session: registered ? AppSession.registeredDemo() : AppSession(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('route table', () {
    test('covers the app screens with unique names and paths', () {
      expect(appScreens, hasLength(45));
      expect(appScreens.map((s) => s.name).toSet(), hasLength(45));
      expect(appScreens.map((s) => s.path).toSet(), hasLength(45));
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
      await _open(tester, spec.path, registered: spec.name != 'HomeNew');
      expect(tester.takeException(), isNull);

      switch (spec.name) {
        case 'Welcome':
          expect(find.text('REGISTER IN 3 STEPS'), findsOneWidget);
        case 'Consent':
          expect(find.text('I agree and continue'), findsOneWidget);
        case 'HomeNew':
          expect(find.text('Register your home first'), findsOneWidget);
        case 'RegGps':
          expect(find.text('Take two GPS readings'), findsOneWidget);
        case 'GpsDenied':
          expect(find.text('Location is turned off'), findsOneWidget);
        case 'RegPin':
          expect(find.text('Place your entrance pin'), findsOneWidget);
        case 'RegAddress':
          expect(find.text('About your house'), findsOneWidget);
        case 'RegReview':
          expect(find.text('Check your details'), findsOneWidget);
        case 'RegDone':
          expect(find.text('Your House ID is ready'), findsOneWidget);
        case 'Household':
          expect(find.text('4 people are linked to this address.'), findsOneWidget);
        case 'Member':
          expect(find.text('Sameera Rashid'), findsWidgets);
        case 'AddMember':
          expect(find.text('Add member'), findsOneWidget);
        case 'Activity':
          expect(find.text('Access activity'), findsOneWidget);
        case 'Settings':
          expect(find.text('PRIVACY'), findsOneWidget);
        case 'Language':
          expect(find.text('Choose your language'), findsOneWidget);
        case 'Profile':
          expect(find.text('Profile details'), findsOneWidget);
        case 'ReportWrong':
          expect(find.text('Send report'), findsOneWidget);
        case 'LastFifty':
          expect(find.text("I'm at the gate"), findsOneWidget);
        case 'DeliverySearch':
          expect(find.text('SEARCH IN'), findsOneWidget);
        case 'DeliveryList':
          expect(find.text('Your deliveries'), findsOneWidget);
        case 'ScanLabel':
          expect(find.text('Scan parcel label'), findsOneWidget);
        case 'LabelRead':
          expect(find.text('Check what we read'), findsOneWidget);
        case 'LabelMatch':
          // No label read yet in this direct-route test.
          expect(find.textContaining('NO MATCH'), findsOneWidget);
        case 'NoMatch':
          expect(find.text('No registered house found'), findsOneWidget);
        case 'DeliveryHouse':
          expect(find.text('Rose Cottage'), findsOneWidget);
        case 'Proof':
          expect(find.text('Confirm the handover'), findsOneWidget);
        case 'DeliveryFailed':
          expect(find.text('What went wrong?'), findsOneWidget);
        case 'History':
          expect(find.text('Delivery history'), findsOneWidget);
        case 'Offline':
          expect(find.text('You are offline'), findsOneWidget);
        case 'Admin':
          expect(find.text('Pending registrations'), findsOneWidget);
        case 'AdminAudit':
          expect(find.text('Who looked at what'), findsOneWidget);
        case 'Login':
          expect(find.text('WELCOME BACK'), findsOneWidget);
        case 'CreateDetails':
          expect(find.text('Create your account'), findsOneWidget);
        case 'NewPassword':
          expect(find.text('Set a new password'), findsOneWidget);
        case 'CreateAccount':
          expect(find.text('Create account'), findsOneWidget);
        case 'ResetPassword':
          expect(find.text('Reset password'), findsOneWidget);
        case 'PartnerSetup':
          expect(find.text('Set your password'), findsOneWidget);
          expect(find.text('DELIVERY PARTNER'), findsOneWidget);
        case 'ChangePassword':
          expect(find.text('Current password'), findsOneWidget);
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
      ('Household', '4 people are linked to this address.'),
      ('Settings', 'PRIVACY'),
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

  testWidgets('before registering, tab routes redirect to HomeNew (no tabs)', (
    tester,
  ) async {
    _tallView(tester);
    await _open(tester, AppRoutes.houseId, registered: false);
    expect(find.text('Register your home first'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('after registering, HomeNew redirects to Home with tabs', (
    tester,
  ) async {
    _tallView(tester);
    await _open(tester, AppRoutes.homeNew);
    expect(find.text('YOUR HOUSE'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('unknown route shows not-found with a way back', (tester) async {
    await _open(tester, '/no-such-page');
    expect(find.text('Page not found'), findsOneWidget);
    await tester.tap(find.text('Go to start'));
    await tester.pumpAndSettle();
    expect(find.text('REGISTER IN 3 STEPS'), findsOneWidget);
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
