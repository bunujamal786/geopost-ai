import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/app/session_store.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// Delivery-partner entry (2026-11-19, r2): Welcome link -> Login (partner)
/// -> OTP -> DeliveryList; mode remembered until Log out.

Future<void> _open(WidgetTester tester, AppSession session, {String location = AppRoutes.welcome}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final router = createRouter(initialLocation: location, session: session);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Finder _field(String hint) => find.widgetWithText(TextFormField, hint);

void main() {
  testWidgets('Welcome link -> partner Login -> OTP -> DeliveryList (no Consent)', (tester) async {
    final store = MemorySessionStore();
    final session = AppSession(store: store);
    await _open(tester, session);

    await _tap(tester, find.text('Delivery partner? Sign in here'));
    expect(find.text('Delivery partner sign in'), findsOneWidget);
    expect(find.text('DELIVERY PARTNER'), findsOneWidget);
    expect(find.text('New to GEOPOST?'), findsNothing, reason: 'residents only');

    await tester.enterText(_field('98765 43210'), '9876544521');
    await _tap(tester, find.text('Log in with a one-time code'));
    expect(find.text('Check your messages'), findsOneWidget);
    await tester.enterText(find.bySemanticsLabel('6-digit code'), '123456');
    await tester.pumpAndSettle();

    expect(find.text('Your deliveries'), findsOneWidget);
    expect(find.text('Your data, in plain words'), findsNothing);
    expect(find.text('Register your home first'), findsNothing);
    expect(session.deliveryMode, isTrue);
    expect(store.deliveryMode, isTrue, reason: 'remembered for the next start');
  });

  testWidgets('partner password sign-in also goes to DeliveryList', (tester) async {
    final session = AppSession(store: MemorySessionStore());
    await _open(tester, session, location: '${AppRoutes.login}?as=partner');
    await tester.enterText(_field('98765 43210'), '9876544521');
    await tester.enterText(_field('Enter your password'), 'anything');
    await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));
    expect(find.text('Your deliveries'), findsOneWidget);
    expect(session.deliveryMode, isTrue);
  });

  testWidgets('next app start in delivery mode opens DeliveryList', (tester) async {
    final store = MemorySessionStore()..deliveryMode = true;
    final session = AppSession(deliveryMode: await store.loadDeliveryMode(), store: store);
    await _open(tester, session);
    expect(find.text('Your deliveries'), findsOneWidget);
  });

  testWidgets('Log out returns to Welcome and clears delivery mode', (tester) async {
    final store = MemorySessionStore()..deliveryMode = true;
    final session = AppSession(deliveryMode: true, store: store);
    await _open(tester, session);
    await _tap(tester, find.bySemanticsLabel('Log out'));
    expect(find.text('REGISTER IN 3 STEPS'), findsOneWidget);
    expect(session.deliveryMode, isFalse);
    expect(store.deliveryMode, isFalse);
  });

  testWidgets('resident path unchanged: Register -> Login -> OTP -> Consent', (tester) async {
    final session = AppSession(store: MemorySessionStore());
    await _open(tester, session);
    await _tap(tester, find.widgetWithText(FilledButton, 'Register your home'));
    expect(find.text('Welcome home'), findsOneWidget);
    expect(find.text('New to GEOPOST?'), findsOneWidget);
    await tester.enterText(_field('98765 43210'), '9876544521');
    await _tap(tester, find.text('Log in with a one-time code'));
    await tester.enterText(find.bySemanticsLabel('6-digit code'), '123456');
    await tester.pumpAndSettle();
    expect(find.text('Your data, in plain words'), findsOneWidget);
    expect(session.deliveryMode, isFalse);
  });
}
