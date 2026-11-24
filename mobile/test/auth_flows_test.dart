import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/screens/start/login_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r8: standard sign-up and log-in with a password, OTP as an option.

class _H {
  _H({AppSession? session}) : session = session ?? AppSession.registeredDemo();

  /// An existing account on this phone (consent given, house registered),
  /// so a successful log-in lands on Home.
  final AppSession session;

  Future<void> open(WidgetTester tester, String location) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final router = createRouter(initialLocation: location, session: session, openUrl: (_) async => false);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
    await tester.pumpAndSettle();
  }
}

Finder _field(String hint) => find.widgetWithText(TextFormField, hint);
Finder get _mobile => _field('98765 43210');
Finder get _password => _field('Enter your password');

EditableText _editable(WidgetTester tester, Finder field) =>
    tester.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText)));

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _enterCode(WidgetTester tester) async {
  expect(find.text('Check your messages'), findsOneWidget);
  await tester.enterText(find.bySemanticsLabel('6-digit code'), '123456');
  await tester.pumpAndSettle();
}

void main() {
  group('Log in (item 2)', () {
    testWidgets('fields, buttons and links', (tester) async {
      await _H().open(tester, AppRoutes.login);
      expect(find.text('WELCOME BACK'), findsOneWidget);
      expect(find.text('Log in'), findsWidgets);
      expect(_editable(tester, _mobile).autofillHints, [AutofillHints.telephoneNumberNational]);
      final pw = _editable(tester, _password);
      expect(pw.obscureText, isTrue);
      expect(pw.autofillHints, [AutofillHints.password]);
      expect(pw.enableIMEPersonalizedLearning, isFalse);
      expect(find.widgetWithText(FilledButton, 'Log in'), findsOneWidget);
      expect(find.text('Forgot password?'), findsOneWidget);
      expect(find.text('Log in with OTP instead'), findsOneWidget);
      expect(find.text('New here?'), findsOneWidget);
      expect(find.byKey(const ValueKey('login-create-account')), findsOneWidget);
    });

    testWidgets('Show/Hide toggles the password and is 48 px', (tester) async {
      await _H().open(tester, AppRoutes.login);
      final toggle = find.bySemanticsLabel('Show password');
      expect(tester.getSize(find.widgetWithText(TextButton, 'Show')).height, greaterThanOrEqualTo(48));
      await tester.tap(toggle);
      await tester.pump();
      expect(_editable(tester, _password).obscureText, isFalse);
      expect(find.bySemanticsLabel('Hide password'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Hide password'));
      await tester.pump();
      expect(_editable(tester, _password).obscureText, isTrue);
    });

    testWidgets('errors: empty form shows both; bad mobile format; short password is a general error', (tester) async {
      await _H().open(tester, AppRoutes.login);
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text('Enter your mobile number.'), findsOneWidget);
      expect(find.text(AuthCopy.enterPassword), findsOneWidget);

      await tester.enterText(_mobile, '12345');
      await tester.enterText(_password, 'secret12');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text('Enter a valid 10-digit Indian mobile number.'), findsOneWidget);

      await tester.enterText(_mobile, '9876544521');
      await tester.enterText(_password, 'short');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text(AuthCopy.wrongLogin), findsOneWidget, reason: 'never says which one');
      expect(find.text('WELCOME BACK'), findsOneWidget, reason: 'stays on Log in');
      expect(
        find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('short')),
        findsNothing,
        reason: 'password never shown in error text',
      );
    });

    testWidgets('password path reaches Home', (tester) async {
      await _H().open(tester, AppRoutes.login);
      await tester.enterText(_mobile, '9876544521');
      await tester.enterText(_password, 'anything8');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text('YOUR HOUSE'), findsOneWidget);
    });

    testWidgets('"Log in with OTP instead" -> Otp -> Home', (tester) async {
      await _H().open(tester, AppRoutes.login);
      await tester.enterText(_mobile, '9876544521');
      await _tap(tester, find.text('Log in with OTP instead'));
      await _enterCode(tester);
      expect(find.text('YOUR HOUSE'), findsOneWidget);
    });

    testWidgets('a phone with no consent yet sees Consent first (FLOW.md)', (tester) async {
      await _H(session: AppSession()).open(tester, AppRoutes.login);
      await tester.enterText(_mobile, '9876544521');
      await tester.enterText(_password, 'anything8');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text('Your data, in plain words'), findsOneWidget);
    });

    testWidgets('the password never goes into a route', (tester) async {
      final h = _H();
      await h.open(tester, AppRoutes.login);
      await tester.enterText(_mobile, '9876544521');
      await tester.enterText(_password, 'Secret123');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      final router = GoRouterLike.of(tester);
      expect(router.contains('Secret123'), isFalse);
      expect(router.contains('9876544521'), isFalse);
    });
  });

  test('LoginScreen titles', () {
    expect(LoginScreen.residentTitle, 'Log in');
    expect(LoginScreen.partnerTitle, 'Delivery partner sign in');
  });
}

/// Reads the current route location from the widget tree.
abstract final class GoRouterLike {
  static String of(WidgetTester tester) {
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    return app.routerConfig!.routeInformationProvider!.value.uri.toString();
  }
}
