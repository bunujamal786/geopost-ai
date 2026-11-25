import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/screens/start/login_screen.dart';
import 'package:geopost_ai/screens/start/password_screens.dart';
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

  group('Create account (item 3)', () {
    Future<_H> toDetails(WidgetTester tester, {AppSession? session}) async {
      final h = _H(session: session ?? AppSession());
      await h.open(tester, AppRoutes.welcome);
      await _tap(tester, find.widgetWithText(FilledButton, 'Create account'));
      expect(find.text('Create account'), findsWidgets);
      await tester.enterText(_mobile, '9876544521');
      await _tap(tester, find.widgetWithText(FilledButton, 'Send code'));
      await _enterCode(tester);
      expect(find.text(CreateAccountDetailsScreen.title), findsOneWidget);
      return h;
    }

    Finder rulesDone() => find.descendant(
      of: find.byKey(const ValueKey('password-checklist')),
      matching: find.byIcon(Icons.check_circle),
    );

    bool createEnabled(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Create account')).onPressed != null;

    testWidgets('route order: Welcome -> mobile -> Otp -> Create your account -> Consent', (tester) async {
      final h = await toDetails(tester);
      await tester.enterText(find.byKey(const ValueKey('signup-name')), 'Meera Nair');
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'garden42');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'garden42');
      await tester.pump();
      await _tap(tester, find.widgetWithText(FilledButton, 'Create account'));
      expect(find.text('Your data, in plain words'), findsOneWidget);
      expect(h.session.userName, 'Meera Nair');
    });

    testWidgets('fields and autofill hints', (tester) async {
      await toDetails(tester);
      final name = tester.widget<TextField>(find.byKey(const ValueKey('signup-name')));
      expect(name.autofillHints, [AutofillHints.name]);
      for (final key in ['new-password', 'confirm-password']) {
        final e = tester.widget<EditableText>(
          find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText)),
        );
        expect(e.autofillHints, [AutofillHints.newPassword]);
        expect(e.obscureText, isTrue);
      }
    });

    testWidgets('rules checklist updates live', (tester) async {
      await toDetails(tester);
      for (final rule in PasswordRules.check('')) {
        expect(find.text(rule.$1), findsOneWidget);
      }
      expect(rulesDone(), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'abc');
      await tester.pump();
      expect(rulesDone(), findsOneWidget, reason: 'a letter only');
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'abc1');
      await tester.pump();
      expect(rulesDone(), findsNWidgets(2));
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'abcdefg1');
      await tester.pump();
      expect(rulesDone(), findsNWidgets(3));
    });

    testWidgets('mismatch message; disabled until rules pass, passwords match and a name is given', (tester) async {
      await toDetails(tester);
      expect(createEnabled(tester), isFalse);
      await tester.enterText(find.byKey(const ValueKey('signup-name')), 'Meera Nair');
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'garden42');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'garden43');
      await tester.pump();
      expect(find.text(AuthCopy.mismatch), findsOneWidget);
      expect(createEnabled(tester), isFalse);
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'garden42');
      await tester.pump();
      expect(find.text(AuthCopy.mismatch), findsNothing);
      expect(createEnabled(tester), isTrue);
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'gardenxx');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'gardenxx');
      await tester.pump();
      expect(createEnabled(tester), isFalse, reason: 'no number');
    });

    testWidgets('the name reaches Profile details', (tester) async {
      final h = await toDetails(tester);
      await tester.enterText(find.byKey(const ValueKey('signup-name')), 'Meera Nair');
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'garden42');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'garden42');
      await tester.pump();
      await _tap(tester, find.widgetWithText(FilledButton, 'Create account'));
      expect(h.session.userName, 'Meera Nair');
      final router = createRouter(initialLocation: AppRoutes.accountProfile, session: h.session);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
      await tester.pumpAndSettle();
      final name = tester.widget<EditableText>(
        find.descendant(of: find.byKey(const ValueKey('profile-name')), matching: find.byType(EditableText)),
      );
      expect(name.controller.text, 'Meera Nair');
    });
  });

  group('Forgot password (item 4)', () {
    Future<void> toNewPassword(WidgetTester tester) async {
      await _H().open(tester, AppRoutes.login);
      await _tap(tester, find.text('Forgot password?'));
      expect(find.text('Reset password'), findsOneWidget);
      await tester.enterText(_mobile, '9876544521');
      await _tap(tester, find.widgetWithText(FilledButton, 'Send code'));
      await _enterCode(tester);
      expect(find.text(NewPasswordScreen.resetTitle), findsOneWidget);
    }

    bool saveEnabled(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save new password')).onPressed != null;

    testWidgets('full path: Log in -> Reset -> Otp -> Set a new password -> "Password changed" -> Home', (tester) async {
      await toNewPassword(tester);
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'newpass77');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'newpass77');
      await tester.pump();
      await _tap(tester, find.widgetWithText(FilledButton, 'Save new password'));
      expect(find.text(NewPasswordScreen.changed), findsOneWidget);
      expect(find.text('YOUR HOUSE'), findsOneWidget, reason: 'logged in on Home');
      expect(GoRouterLike.of(tester).contains('newpass77'), isFalse);
    });

    testWidgets('same rules and checklist (autofill newPassword)', (tester) async {
      await toNewPassword(tester);
      expect(find.byKey(const ValueKey('password-checklist')), findsOneWidget);
      final e = tester.widget<EditableText>(
        find.descendant(of: find.byKey(const ValueKey('new-password')), matching: find.byType(EditableText)),
      );
      expect(e.autofillHints, [AutofillHints.newPassword]);
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'short1');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'short1');
      await tester.pump();
      expect(saveEnabled(tester), isFalse, reason: 'under 8 characters');
      await tester.enterText(find.byKey(const ValueKey('new-password')), '12345678');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), '12345678');
      await tester.pump();
      expect(saveEnabled(tester), isFalse, reason: 'no letter');
    });

    testWidgets('mismatch keeps Save disabled', (tester) async {
      await toNewPassword(tester);
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'newpass77');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'newpass78');
      await tester.pump();
      expect(find.text(AuthCopy.mismatch), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
    });
  });

  group('Settings > Change password (item 5)', () {
    Future<void> toChange(WidgetTester tester) async {
      await _H().open(tester, AppRoutes.settings);
      await _tap(tester, find.text('Change password'));
      expect(find.text(ChangePasswordScreen.title), findsWidgets);
    }

    Finder current() => find.byKey(const ValueKey('current-password'));
    bool changeEnabled(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, ChangePasswordScreen.title)).onPressed != null;

    testWidgets('fields: current (autofill password), new + confirm (newPassword), checklist', (tester) async {
      await toChange(tester);
      final e = tester.widget<EditableText>(find.descendant(of: current(), matching: find.byType(EditableText)));
      expect(e.autofillHints, [AutofillHints.password]);
      expect(e.obscureText, isTrue);
      expect(find.text('New password'), findsOneWidget);
      expect(find.text('Confirm password'), findsOneWidget);
      expect(find.byKey(const ValueKey('password-checklist')), findsOneWidget);
    });

    testWidgets('rules: disabled until current is filled, rules pass and both match', (tester) async {
      await toChange(tester);
      expect(changeEnabled(tester), isFalse);
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'garden42');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'garden42');
      await tester.pump();
      expect(changeEnabled(tester), isFalse, reason: 'no current password');
      await tester.enterText(current(), 'oldpass11');
      await tester.pump();
      expect(changeEnabled(tester), isTrue);
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'garden43');
      await tester.pump();
      expect(find.text(AuthCopy.mismatch), findsOneWidget);
      expect(changeEnabled(tester), isFalse);
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'gardenxx');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'gardenxx');
      await tester.pump();
      expect(changeEnabled(tester), isFalse, reason: 'no number');
    });

    testWidgets('demo: a current password under 8 characters is refused', (tester) async {
      await toChange(tester);
      await tester.enterText(current(), 'short');
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'garden42');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'garden42');
      await tester.pump();
      await _tap(tester, find.widgetWithText(FilledButton, ChangePasswordScreen.title));
      expect(find.text(AuthCopy.wrongCurrent), findsOneWidget);
      expect(find.text(ChangePasswordScreen.changed), findsNothing);
      final error = tester.widget<Text>(find.byKey(const ValueKey('current-password-error')));
      expect(error.data, AuthCopy.wrongCurrent, reason: 'the password is never in the error text');
    });

    testWidgets('success: "Password changed" and back on Settings; no password in the route', (tester) async {
      await toChange(tester);
      await tester.enterText(current(), 'oldpass11');
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'garden42');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'garden42');
      await tester.pump();
      await _tap(tester, find.widgetWithText(FilledButton, ChangePasswordScreen.title));
      expect(find.text(ChangePasswordScreen.changed), findsOneWidget);
      expect(find.text('Profile details'), findsOneWidget, reason: 'back on Settings');
      final location = GoRouterLike.of(tester);
      expect(location, AppRoutes.settings);
      expect(location.contains('garden42') || location.contains('oldpass11'), isFalse);
    });

    testWidgets('Profile details unchanged: mobile masked, not editable', (tester) async {
      await _H().open(tester, AppRoutes.settingsProfile);
      expect(find.text('+91 98•••• 4521'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget, reason: 'only the name');
    });
  });

  group('Delivery partner sign-in (item 6)', () {
    Future<_H> toPartnerLogin(WidgetTester tester) async {
      final h = _H(session: AppSession());
      await h.open(tester, AppRoutes.welcome);
      await _tap(tester, find.text('Delivery partner? Sign in here'));
      expect(find.text(LoginScreen.partnerTitle), findsOneWidget);
      return h;
    }

    void expectToday(_H h) {
      expect(find.text('Your deliveries'), findsOneWidget, reason: 'Today');
      expect(find.text('Your data, in plain words'), findsNothing, reason: 'no Consent for partners');
      expect(h.session.deliveryMode, isTrue);
    }

    testWidgets('partner Log in: note, password, OTP and Forgot; NO Create account', (tester) async {
      await toPartnerLogin(tester);
      expect(find.text(LoginScreen.partnerLine), findsOneWidget);
      expect(_password, findsOneWidget);
      expect(find.text('Log in with OTP instead'), findsOneWidget);
      expect(find.text('Forgot password?'), findsOneWidget);
      expect(find.text('New here?'), findsNothing);
      expect(find.byKey(const ValueKey('login-create-account')), findsNothing);
      expect(find.text('Create account'), findsNothing);
      expect(find.text('First time?'), findsOneWidget);
      expect(find.byKey(const ValueKey('login-partner-setup')), findsOneWidget);
    });

    testWidgets('resident Log in has no "First time? Set your password"', (tester) async {
      await _H().open(tester, AppRoutes.login);
      expect(find.byKey(const ValueKey('login-partner-setup')), findsNothing);
    });

    testWidgets('password path reaches Today', (tester) async {
      final h = await toPartnerLogin(tester);
      await tester.enterText(_mobile, '9876544521');
      await tester.enterText(_password, 'anything8');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expectToday(h);
    });

    testWidgets('OTP path reaches Today', (tester) async {
      final h = await toPartnerLogin(tester);
      await tester.enterText(_mobile, '9876544521');
      await _tap(tester, find.text('Log in with OTP instead'));
      await _enterCode(tester);
      expectToday(h);
    });

    testWidgets('first time: Set your password -> Otp -> Set your password -> Today', (tester) async {
      final h = await toPartnerLogin(tester);
      await _tap(tester, find.byKey(const ValueKey('login-partner-setup')));
      expect(find.text(NewPasswordScreen.setupTitle), findsOneWidget);
      expect(find.text('DELIVERY PARTNER'), findsOneWidget);
      await tester.enterText(_mobile, '9876544521');
      await _tap(tester, find.widgetWithText(FilledButton, 'Send code'));
      await _enterCode(tester);
      expect(find.text(NewPasswordScreen.setupTitle), findsOneWidget);
      expect(find.byKey(const ValueKey('password-checklist')), findsOneWidget, reason: 'same rules');
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'route66x');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'route67x');
      await tester.pump();
      expect(find.text(AuthCopy.mismatch), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Set password')).onPressed,
        isNull,
      );
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'route66x');
      await tester.pump();
      await _tap(tester, find.widgetWithText(FilledButton, 'Set password'));
      expectToday(h);
      expect(GoRouterLike.of(tester).contains('route66x'), isFalse);
    });

    testWidgets('partner Forgot password reaches Today', (tester) async {
      final h = await toPartnerLogin(tester);
      await _tap(tester, find.text('Forgot password?'));
      expect(find.text('Reset password'), findsOneWidget);
      await tester.enterText(_mobile, '9876544521');
      await _tap(tester, find.widgetWithText(FilledButton, 'Send code'));
      await _enterCode(tester);
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'newpass77');
      await tester.enterText(find.byKey(const ValueKey('confirm-password')), 'newpass77');
      await tester.pump();
      await _tap(tester, find.widgetWithText(FilledButton, 'Save new password'));
      expectToday(h);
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
