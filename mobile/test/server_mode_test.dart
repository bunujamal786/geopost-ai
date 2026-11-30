// A1 item 5: server mode is wired in only when API_BASE_URL is set.
// The fake server is the one from server_auth_repository_test.dart (MockClient).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/api/api_client.dart';
import 'package:geopost_ai/api/api_config.dart';
import 'package:geopost_ai/app/build_info.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/server_mode.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/app/session_store.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/server_auth_repository.dart';
import 'package:geopost_ai/data/server_house_repository.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:http/http.dart' as http;

import 'server_auth_repository_test.dart' show FakeServer;

final base = Uri.parse('http://192.168.1.12:8000');

Finder _field(String hint) => find.widgetWithText(TextFormField, hint);
Finder get _mobile => _field('98765 43210');
Finder get _password => _field('Enter your password');

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, String location, AppSession session, {AuthRepository? auth, Uri? apiBaseUri}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final router = createRouter(
    initialLocation: location,
    session: session,
    auth: auth,
    apiBaseUri: apiBaseUri,
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
}

void main() {
  group('which sign-in', () {
    test('this test build has no API_BASE_URL: demo mode', () {
      expect(ApiConfig.isServerMode, isFalse);
      expect(buildLabelText(), appBuildLabel);
    });

    test('no base address -> demo sign-in, nothing hooked to Log out', () {
      final session = AppSession();
      expect(authRepositoryFor(session), isA<DemoAuthRepository>());
      expect(session.onSignOut, isNull);
    });

    test('a base address -> ServerAuthRepository, Log out ends the server session', () async {
      final server = FakeServer();
      final session = AppSession();
      final auth = authRepositoryFor(session, baseUri: base, client: server.client);
      expect(auth, isA<ServerAuthRepository>());
      expect(auth.isDemo, isFalse);

      await auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1');
      expect(session.userName, 'Fathima P', reason: 'the name from the server');
      session.signOut();
      await Future<void>.delayed(Duration.zero);
      expect(server.paths.last, '/auth/logout');
      expect((auth as ServerAuthRepository).isSignedIn, isFalse);
    });

    testWidgets('createRouter: server mode hides the demo sign-in notice', (tester) async {
      await _open(tester, AppRoutes.login, AppSession());
      expect(find.text(DemoCopy.signInNotice), findsOneWidget);
      await _open(tester, AppRoutes.login, AppSession(), apiBaseUri: base);
      expect(find.text(DemoCopy.signInNotice), findsNothing);
    });
  });

  group('screens in server mode', () {
    late FakeServer server;
    late ServerAuthRepository auth;
    late AppSession session;

    setUp(() {
      server = FakeServer();
      session = AppSession(store: MemorySessionStore());
      auth = ServerAuthRepository(api: ApiClient(baseUri: base, client: server.client), onSignedIn: session.setUserName);
    });

    testWidgets('resident log-in -> Consent, name from the server', (tester) async {
      await _open(tester, AppRoutes.login, session, auth: auth);
      await tester.enterText(_mobile, '9876543210');
      await tester.enterText(_password, 'Secret-pass1');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text('Your data, in plain words'), findsOneWidget);
      expect(server.last('/auth/login').body, {'phone': '+919876543210', 'password': 'Secret-pass1'});
      expect(session.userName, 'Fathima P');
      expect(find.text('Secret-pass1'), findsNothing);
    });

    testWidgets('wrong password and no server show the app texts', (tester) async {
      server.on('/auth/login', (401, {'error': 'wrong_mobile_or_password'}));
      server.on('/auth/login', http.ClientException('Failed host lookup'));
      await _open(tester, AppRoutes.login, session, auth: auth);
      await tester.enterText(_mobile, '9876543210');
      await tester.enterText(_password, 'Wrong-pass1');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text(AuthCopy.wrongLogin), findsOneWidget);
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text(AuthCopy.network), findsOneWidget);
      expect(find.text('Log in'), findsWidgets, reason: 'still on Log in');
    });

    testWidgets('partner sign-in with a resident account fails with the normal text', (tester) async {
      await _open(tester, '${AppRoutes.login}?as=partner', session, auth: auth);
      await tester.enterText(_mobile, '9876543210');
      await tester.enterText(_password, 'Secret-pass1');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text(AuthCopy.wrongLogin), findsOneWidget);
      expect(server.paths, ['/auth/login', '/auth/logout']);
      expect(session.deliveryMode, isFalse);
    });

    testWidgets('partner OTP log-in -> Today; resend asks the server again', (tester) async {
      server.role = 'delivery_partner';
      server.on('/auth/otp/verify', (200, server.session()));
      await _open(tester, '${AppRoutes.login}?as=partner', session, auth: auth);
      await tester.enterText(_mobile, '9876543210');
      await _tap(tester, find.text('Log in with OTP instead'));
      expect(find.text('Check your messages'), findsOneWidget);
      expect(find.text(DemoCopy.signInNotice), findsNothing);

      await tester.pump(const Duration(seconds: 61));
      await _tap(tester, find.text('Resend code'));
      expect(find.text(AuthCopy.codeResent), findsOneWidget);
      expect(server.sent.where((s) => s.path == '/auth/otp/request').map((s) => s.body), [
        {'phone': '+919876543210', 'purpose': 'login'},
        {'phone': '+919876543210', 'purpose': 'login'},
      ]);

      await tester.enterText(find.bySemanticsLabel('6-digit code'), '123456');
      await tester.pumpAndSettle();
      expect(find.text('Your deliveries'), findsOneWidget);
      expect(auth.role, 'delivery_partner');
    });

    testWidgets('forgot password sends purpose reset', (tester) async {
      await _open(tester, AppRoutes.resetPassword, session, auth: auth);
      await tester.enterText(_mobile, '9876543210');
      await _tap(tester, find.widgetWithText(FilledButton, 'Send code'));
      expect(server.last('/auth/otp/request').body, {'phone': '+919876543210', 'purpose': 'reset'});
    });

    testWidgets('partner set-up sends purpose setup', (tester) async {
      await _open(tester, AppRoutes.partnerSetup, session, auth: auth);
      await tester.enterText(_mobile, '9876543210');
      await _tap(tester, find.widgetWithText(FilledButton, 'Send code'));
      expect(server.last('/auth/otp/request').body, {'phone': '+919876543210', 'purpose': 'setup'});
    });
  });

  group('A2 wiring', () {
    testWidgets('createRouter with a base address: house, household, registration and photos use the server', (tester) async {
      final server = FakeServer();
      server.on('/houses', (200, {'houses': <Object>[]}));
      final session = AppSession(store: MemorySessionStore());
      final srv = ServerRepositories(session, baseUri: base, client: server.client);
      await _open(tester, AppRoutes.login, session, apiBaseUri: base);
      // Without an injected `server`, the router builds its own: the demo
      // notice is gone and Log out is hooked to the server.
      expect(find.text(DemoCopy.signInNotice), findsNothing);
      expect(session.onSignOut, isNotNull);
      expect(srv.houses, isA<ServerHouseRepository>());
      expect(srv.household.isDemo, isFalse);
      expect(srv.registration.isDemo, isFalse);
    });

    test('Settings number from GET /me: last 4 only', () async {
      final server = FakeServer();
      server.on('/houses', (200, {'houses': <Object>[]}));
      final session = AppSession(store: MemorySessionStore());
      final srv = ServerRepositories(session, baseUri: base, client: server.client);
      expect(session.maskedMobile, '+91 98•••• 4521', reason: 'demo default before sign-in');
      await srv.auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1');
      expect(session.maskedMobile, '+91 •••••• 3210');
      expect(session.maskedMobile, isNot(contains('98765')));
    });

    testWidgets('Settings in server mode shows the /me number', (tester) async {
      final server = FakeServer();
      server.on('/houses', (200, {'houses': <Object>[]}));
      final session = AppSession(store: MemorySessionStore());
      final srv = ServerRepositories(session, baseUri: base, client: server.client);
      await tester.runAsync(() => srv.auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1'));
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final router = createRouter(initialLocation: AppRoutes.account, session: session, server: srv, openUrl: (_) async => false);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
      await tester.pumpAndSettle();
      expect(find.text('+91 •••••• 3210 · Owner'), findsOneWidget);
    });
  });

  group('label and Settings line', () {
    testWidgets('" · server" and the Settings line only in server mode', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Column(children: [BuildLabel(serverMode: true), ServerModeNote(serverMode: true)]),
      ));
      expect(find.text('$appBuildLabel · server'), findsOneWidget);
      expect(find.text(ServerModeNote.text), findsOneWidget);

      await tester.pumpWidget(const MaterialApp(
        home: Column(children: [BuildLabel(serverMode: false), ServerModeNote(serverMode: false)]),
      ));
      expect(find.text(appBuildLabel), findsOneWidget);
      expect(find.textContaining('server'), findsNothing);
    });

    testWidgets('demo Settings shows the plain label and no server line', (tester) async {
      await _open(tester, AppRoutes.settings, AppSession.registeredDemo());
      await tester.scrollUntilVisible(find.text(appBuildLabel), 300);
      expect(find.text(appBuildLabel), findsOneWidget);
      expect(find.text(ServerModeNote.text), findsNothing);
    });
  });
}
