import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/build_info.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/main.dart';
import 'package:geopost_ai/screens/start/login_screen.dart';
import 'package:geopost_ai/screens/start/welcome_pictures.dart';
import 'package:geopost_ai/screens/start/welcome_screen.dart';

void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<void> _open(WidgetTester tester, String location) async {
  await tester.pumpWidget(GeoPostApp(initialLocation: location));
  await tester.pumpAndSettle();
}

Finder _field(String hint) => find.widgetWithText(TextFormField, hint);

/// Scrolls [finder] into view, then taps it. Test fonts render wider than
/// Inter/Newsreader, so buttons can sit below the fold in widget tests.
Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

void main() {
  group('demo auth helpers', () {
    test('mobile validation matches the registration rule', () {
      expect(validateIndianMobile('9876543210'), isNull);
      expect(validateIndianMobile('98765 43210'), isNull);
      expect(validateIndianMobile(''), isNotNull);
      expect(validateIndianMobile('5876543210'), isNotNull);
      expect(validateIndianMobile('987654321'), isNotNull);
    });

    test('masking shows only the first two and last four digits', () {
      final masked = maskIndianMobile('9876544521');
      expect(masked, '+91 98•••• 4521');
      expect(masked, isNot(contains('765')));
    });

    test('demo repository accepts any 6 digits and nothing else', () async {
      final auth = DemoAuthRepository();
      expect(auth.isDemo, isTrue);
      await auth.requestOtp('9876544521');
      expect(auth.pendingMaskedMobile, '+91 98•••• 4521');
      expect(() => auth.verifyOtp('123'), throwsA(isA<AuthException>()));
      await auth.verifyOtp('000000');
      expect(auth.isSignedIn, isTrue);
      expect(auth.pendingMaskedMobile, isNull);
    });
  });

  group('Welcome', () {
    testWidgets('3-steps design in the FLOW.md order', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.welcome);
      expect(find.text('REGISTER IN 3 STEPS'), findsOneWidget);
      expect(find.text('Find your home. Show your door.'), findsOneWidget);
      final first = tester.getTopLeft(find.text('Mark your gate'));
      final second = tester.getTopLeft(find.text('Place the entrance pin'));
      final third = tester.getTopLeft(find.text('Add house details'));
      expect(first.dy < second.dy && second.dy < third.dy, isTrue);
      expect(find.text('Pilot area · Mongam, Manjeri, Malappuram'), findsOneWidget);
      expect(find.text('Get Started'), findsNothing);
    });

    testWidgets('pictures change every 3 s; no dots, nothing to tap', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.welcome);
      expect(find.bySemanticsLabel(WelcomePictures.labels[0]), findsOneWidget);
      expect(find.bySemanticsLabel('Pictures'), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'^Picture \d')), findsNothing);
      for (final next in [1, 2, 0]) {
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.bySemanticsLabel(WelcomePictures.labels[next]), findsOneWidget);
      }
    });

    testWidgets('reduce motion: pictures do not auto-change', (tester) async {
      _phoneView(tester);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await _open(tester, AppRoutes.welcome);
      await tester.pump(const Duration(seconds: 7));
      expect(find.bySemanticsLabel(WelcomePictures.labels[0]), findsOneWidget);
    });

    test('phone language is pre-selected on first launch', () {
      expect(languageForLocale(const Locale('ml', 'IN')), AppLanguage.malayalam);
      expect(languageForLocale(const Locale('en', 'IN')), AppLanguage.english);
      expect(languageForLocale(const Locale('hi')), AppLanguage.english);
    });

    testWidgets('shows the build label', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.welcome);
      expect(find.text(appBuildLabel), findsOneWidget);
      expect(appBuildLabel, startsWith('full-structure · '));
    });

    testWidgets('r8: "Create account" and "Log in" buttons plus the partner link', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.welcome);
      expect(find.widgetWithText(FilledButton, 'Create account'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Log in'), findsOneWidget);
      expect(find.text('Continue with mobile number'), findsNothing);
      expect(find.text('Delivery partner? Sign in here'), findsOneWidget);
      await _tapVisible(tester, find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.text(SendCodeScreen.titleFor(AuthPurpose.signup)), findsOneWidget);
    });

    testWidgets('EN | Malayalam switch changes the Welcome text', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.welcome);
      await tester.tap(find.bySemanticsLabel('Malayalam'));
      await tester.pumpAndSettle();
      expect(find.text(WelcomeStrings.of(AppLanguage.malayalam).title), findsOneWidget);
      expect(find.text('Find your home. Show your door.'), findsNothing);
      await tester.tap(find.bySemanticsLabel('English'));
      await tester.pumpAndSettle();
      expect(find.text('Find your home. Show your door.'), findsOneWidget);
    });

    testWidgets('Log in opens Login and back returns', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.welcome);
      await _tapVisible(tester, find.widgetWithText(OutlinedButton, 'Log in'));
      await tester.pumpAndSettle();
      expect(find.text(LoginScreen.residentEyebrow), findsOneWidget);
      // Login has no on-screen back button in the design: use system back.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Find your home. Show your door.'), findsOneWidget);
    });
  });

  group('Login', () {
    testWidgets('is labelled as demo sign-in', (tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.login);
      expect(find.text('DEMO SIGN-IN'), findsOneWidget);
      expect(find.text(DemoCopy.signInNotice), findsOneWidget);
    });

  });

  group('Otp', () {
    Future<void> openFromLogin(WidgetTester tester) async {
      _phoneView(tester);
      await _open(tester, AppRoutes.login);
      await tester.enterText(_field('98765 43210'), '9876544521');
      await _tapVisible(tester, find.text('Log in with OTP instead'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows only the masked number and the demo label', (
      tester,
    ) async {
      await openFromLogin(tester);
      expect(find.text('Check your messages'), findsOneWidget);
      expect(find.textContaining('+91 98•••• 4521'), findsOneWidget);
      expect(find.textContaining('9876544521'), findsNothing);
      expect(find.text('DEMO SIGN-IN'), findsOneWidget);
      expect(find.text('GEOPOST never asks for this code by call or chat.'), findsOneWidget);
    });

    testWidgets('rejects an incomplete code', (tester) async {
      await openFromLogin(tester);
      await tester.enterText(find.bySemanticsLabel('6-digit code'), '123');
      await _tapVisible(tester, find.text('Verify and continue'));
      await tester.pumpAndSettle();
      expect(find.text('Enter all 6 digits of the code.'), findsOneWidget);
      expect(find.text('Check your messages'), findsOneWidget);
    });

    testWidgets('6 digits verifies and opens Consent (FLOW.md)', (tester) async {
      await openFromLogin(tester);
      await tester.enterText(find.bySemanticsLabel('6-digit code'), '123456');
      await tester.pumpAndSettle();
      expect(find.text('Your data, in plain words'), findsOneWidget);
      expect(find.text('Check your messages'), findsNothing);
    });

    testWidgets('resend countdown runs, then offers a demo resend', (
      tester,
    ) async {
      await openFromLogin(tester);
      expect(find.text('Resend code in 1:00'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Resend code in 0:59'), findsOneWidget);
      await tester.pump(const Duration(seconds: 60));
      await _tapVisible(tester, find.text('Resend code'));
      await tester.pump();
      expect(find.text('Demo: no code was sent.'), findsOneWidget);
    });

    testWidgets('back and Change number return to Login', (tester) async {
      await openFromLogin(tester);
      await tester.tap(find.bySemanticsLabel('Back to log in'));
      await tester.pumpAndSettle();
      expect(find.text(LoginScreen.residentEyebrow), findsOneWidget);

      await _tapVisible(tester, find.text('Log in with OTP instead'));
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Change number'));
      await tester.pumpAndSettle();
      expect(find.text(LoginScreen.residentEyebrow), findsOneWidget);
    });
  });

  for (final path in [AppRoutes.welcome, AppRoutes.login, AppRoutes.otp]) {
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

        // Scroll to the bottom; still no overflow and the main button exists.
        await tester.fling(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -1500),
          3000,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(FilledButton), findsOneWidget);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  }
}
