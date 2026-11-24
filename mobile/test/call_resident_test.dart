import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/delivery_repository.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/household_repository.dart';
import 'package:geopost_ai/screens/delivery/call_resident.dart';
import 'package:geopost_ai/screens/register/reg_address_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r7 item 5: privacy-safe "Call resident" (demo). The partner never sees
/// the resident's number and the app never opens the phone dialer.

class _H {
  _H({AppSession? session}) : session = session ?? AppSession();

  final AppSession session;
  final delivery = DemoDeliveryRepository();
  final household = DemoHouseholdRepository();
  final opened = <Uri>[];

  Future<void> open(WidgetTester tester, String location) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final router = createRouter(
      initialLocation: location,
      session: session,
      delivery: delivery,
      household: household,
      reverse: const DemoReverseGeocoder(),
      openUrl: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
    await tester.pumpAndSettle();
  }
}

Finder get _call => find.byKey(const ValueKey('call-resident'));

bool _enabled(WidgetTester tester) => tester.widget<ButtonStyleButton>(_call).onPressed != null;

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('disabled when the resident has not allowed calls, with the reason', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-03')); // Kunnath Villa: no
    expect(_enabled(tester), isFalse);
    expect(find.text(CallCopy.notAllowed), findsOneWidget);
  });

  testWidgets('active on an open, assigned parcel whose resident allowed calls', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-02')); // Palliyal: yes
    expect(_enabled(tester), isTrue);
    expect(find.byKey(const ValueKey('call-reason')), findsNothing);
  });

  testWidgets('disabled after Complete ("Delivery completed")', (tester) async {
    final h = _H();
    await h.delivery.complete('j-demo-02', HandoverMethod.resident);
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-02'));
    expect(_enabled(tester), isFalse);
    expect(find.text(CallCopy.completed), findsOneWidget);
  });

  testWidgets("demo: the resident's own house follows this phone's Allow calls", (tester) async {
    final h = _H(session: AppSession.registeredDemo());
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-01')); // Rose Cottage
    expect(_enabled(tester), isFalse, reason: 'calls not allowed yet');
    h.session.setCallsAllowed(true);
    await tester.pumpAndSettle();
    expect(_enabled(tester), isTrue);
    h.session.setCallsAllowed(false);
    await tester.pumpAndSettle();
    expect(_enabled(tester), isFalse, reason: 'withdrawn any time');
  });

  testWidgets('sheet: "Call <first name>? Both numbers stay hidden." and no digits', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-02'));
    await _tap(tester, _call);
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('Call Fathima?')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text(CallCopy.hidden)), findsOneWidget);
    for (final rt in tester.widgetList<RichText>(find.descendant(of: sheet, matching: find.byType(RichText)))) {
      expect(RegExp(r'\d').hasMatch(rt.text.toPlainText()), isFalse, reason: rt.text.toPlainText());
    }
  });

  testWidgets('Call: demo message, "Call requested" in the access log, no dialer', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-02'));
    final before = h.household.events.length;
    await _tap(tester, _call);
    await _tap(tester, find.widgetWithText(FilledButton, 'Call'));
    expect(find.text(DemoCallService.demoMessage), findsOneWidget);
    expect(h.household.events.length, before + 1);
    final e = h.household.events.first;
    expect(e.title, 'Call requested');
    expect(e.kind, AccessEventKind.callRequested);
    expect(RegExp(r'\d{4,}').hasMatch(e.detail), isFalse, reason: 'no number in the log');
    expect(h.opened, isEmpty, reason: 'nothing launched: no tel:, no dialer');
  });

  testWidgets('Cancel writes nothing', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.deliveryHouse('j-demo-02'));
    final before = h.household.events.length;
    await _tap(tester, _call);
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Cancel'));
    expect(h.household.events.length, before);
  });

  testWidgets('the resident sees "Call requested" in Access activity', (tester) async {
    final h = _H(session: AppSession.registeredDemo());
    h.household.logCallRequested(partner: 'Delivery partner', time: '10:15');
    await h.open(tester, AppRoutes.activity);
    expect(find.text('Call requested'), findsOneWidget);
  });

  testWidgets('Last 50 metres has the same Call resident button', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.lastFifty('j-demo-02'));
    expect(_call, findsOneWidget);
    expect(_enabled(tester), isTrue);
    await _tap(tester, _call);
    expect(find.text('Call Fathima?'), findsOneWidget);
  });

  testWidgets('About your house: call checkbox unticked; ticking saves on Continue', (tester) async {
    final h = _H(session: AppSession(consentGiven: true));
    await h.open(tester, AppRoutes.regAddress);
    expect(find.text(RegAddressScreen.callConsent), findsOneWidget);
    final box = find.byKey(const ValueKey('allow-calls'));
    expect(tester.widget<Checkbox>(box).value, isFalse);
    await _tap(tester, box);
    expect(tester.widget<Checkbox>(box).value, isTrue);
    expect(h.session.callsAllowed, isFalse, reason: 'saved only on Continue');
    await tester.enterText(find.byKey(const ValueKey('address-name')), 'Jasmine Villa');
    await tester.enterText(find.byKey(const ValueKey('address-road')), 'Kozhithai Road');
    await tester.enterText(find.byKey(const ValueKey('address-area')), 'Mongam');
    await tester.enterText(find.byKey(const ValueKey('address-pin')), '676121');
    await tester.pump();
    await _tap(tester, find.widgetWithText(FilledButton, 'Continue'));
    expect(h.session.callsAllowed, isTrue);
  });

  testWidgets('Settings > Allow calls switch, withdrawable', (tester) async {
    final h = _H(session: AppSession(consentGiven: true, registered: true, callsAllowed: true));
    await h.open(tester, AppRoutes.settings);
    final row = find.ancestor(of: find.text('Allow calls'), matching: find.byType(MergeSemantics)).first;
    final toggle = find.descendant(of: row, matching: find.byType(Switch));
    expect(tester.widget<Switch>(toggle).value, isTrue);
    await _tap(tester, toggle);
    expect(h.session.callsAllowed, isFalse);
    await _tap(tester, toggle);
    expect(h.session.callsAllowed, isTrue);
  });

  test('no tel: or sms: launch anywhere in the app code', () {
    final banned = RegExp(r'''tel:|sms:|scheme:\s*['"](tel|sms)['"]|ACTION_DIAL|ACTION_CALL''');
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final src = file.readAsStringSync();
      expect(banned.hasMatch(src), isFalse, reason: file.path);
    }
  });
}
