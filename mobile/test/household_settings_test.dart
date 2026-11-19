import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/build_info.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/household_repository.dart';
import 'package:geopost_ai/screens/household/household_screens.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// Part C: Household (empty state, list, member, add), Access activity,
/// Settings (Language, Delivery partner access), Report wrong location.

class _H {
  _H({bool registered = true, bool fullDemo = true})
    : session = AppSession(consentGiven: true, registered: registered),
      household = DemoHouseholdRepository(fullDemo: fullDemo);

  final AppSession session;
  final DemoHouseholdRepository household;

  Future<void> open(WidgetTester tester, String location) async {
    final router = createRouter(initialLocation: location, session: session, household: household);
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

void main() {
  testWidgets('after registering: household empty state "Only you so far"', (tester) async {
    _phone(tester);
    await _H(fullDemo: false).open(tester, AppRoutes.household);
    expect(find.text(HouseholdScreen.emptyLine), findsOneWidget);
    expect(find.text('Add your family'), findsOneWidget);
    expect(find.text('Rashid Ali (You)'), findsOneWidget);
  });

  testWidgets('add a member: consent required, phone stored masked only', (tester) async {
    _phone(tester);
    final h = _H(fullDemo: false);
    await h.open(tester, AppRoutes.household);
    await _tap(tester, find.widgetWithText(FilledButton, 'Add a member'));
    // No mobile yet: no invite wording.
    expect(find.widgetWithText(FilledButton, 'Send invite'), findsNothing);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add member')).onPressed,
      isNull,
    );
    expect(find.textContaining('They get an invite link'), findsNothing);
    await _tap(tester, find.bySemanticsLabel('This person has agreed to be listed at this address.'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Add member'));
    expect(find.text('Enter their name.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'As on their ID'), 'Sameera Rashid');
    await tester.enterText(find.widgetWithText(TextFormField, '98765 43210'), '9412340873');
    await tester.pump();
    // With a mobile: invite wording.
    expect(find.widgetWithText(FilledButton, 'Send invite'), findsOneWidget);
    expect(find.textContaining('They get an invite link'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('ID and entrance'));
    expect(find.textContaining('They can also see the entrance pin'), findsOneWidget);
    await _tap(tester, find.widgetWithText(FilledButton, 'Send invite'));

    expect(find.text('Invite sent to Sameera (demo: no SMS was sent).'), findsOneWidget);
    expect(find.text('2 people are linked to this address.'), findsOneWidget);
    expect(find.text('Spouse · +91 94•••• 0873'), findsOneWidget);
    expect(find.textContaining('9412340873'), findsNothing);
    expect(h.household.members.last.maskedPhone, '+91 94•••• 0873');
    expect(h.household.events.first.title, 'Invite sent to Sameera Rashid');
  });

  testWidgets('add member without a mobile: added at once, no invite', (tester) async {
    _phone(tester);
    final h = _H(fullDemo: false);
    await h.open(tester, AppRoutes.addMember);
    expect(find.text('Mobile number (optional)'), findsOneWidget);
    expect(find.textContaining('Leave empty for children or elders without a phone'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'As on their ID'), 'Ayisha Rashid');
    await _tap(tester, find.bySemanticsLabel('Child'));
    await _tap(tester, find.bySemanticsLabel('This person has agreed to be listed at this address.'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Add member'));

    expect(find.text('Member added: Ayisha.'), findsOneWidget);
    expect(find.text('2 people are linked to this address.'), findsOneWidget);
    final added = h.household.members.last;
    expect(added.maskedPhone, isEmpty);
    expect(added.status, MemberStatus.active, reason: 'not invited / waiting');
    expect(find.text('Child'), findsOneWidget, reason: 'relation only, no " · "');
    expect(find.textContaining('Child · '), findsNothing);
    expect(h.household.events.first.title, 'Member added');

    await _tap(tester, find.bySemanticsLabel(RegExp('^Ayisha Rashid')));
    expect(find.text('Not added'), findsWidgets);
  });

  testWidgets('relationship emoji are shown but not read by screen readers', (tester) async {
    _phone(tester);
    final handle = tester.ensureSemantics();
    await _H().open(tester, AppRoutes.household);
    expect(find.text('🏠'), findsOneWidget, reason: 'owner row');
    expect(find.text('💑'), findsOneWidget);
    expect(find.text('🧒'), findsOneWidget);
    expect(find.text('🧓'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Sameera Rashid, Spouse, active\$')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('💑')), findsNothing);

    await _tap(tester, find.widgetWithText(FilledButton, 'Add a member'));
    for (final e in ['💑', '🧓', '🧒', '🔑', '👤']) {
      expect(find.text(e), findsOneWidget, reason: e);
    }
    expect(find.bySemanticsLabel('Tenant'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('🔑')), findsNothing);
    handle.dispose();
  });

  testWidgets('add member: a wrong mobile still shows the error', (tester) async {
    _phone(tester);
    final h = _H(fullDemo: false);
    await h.open(tester, AppRoutes.addMember);
    await tester.enterText(find.widgetWithText(TextFormField, 'As on their ID'), 'Moideen Haji');
    await tester.enterText(find.widgetWithText(TextFormField, '98765 43210'), '12345');
    await _tap(tester, find.bySemanticsLabel('This person has agreed to be listed at this address.'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Send invite'));
    expect(find.text('Enter a valid 10-digit Indian mobile number.'), findsOneWidget);
    expect(h.household.members, hasLength(1), reason: 'nothing added');
  });

  test('mobile is optional only on Add member; Login still requires it', () {
    expect(optionalIndianMobile(''), isNull);
    expect(optionalIndianMobile('9412340873'), isNull);
    expect(optionalIndianMobile('12345'), isNotNull);
    expect(validateIndianMobile(''), isNotNull, reason: 'Login validator unchanged');
  });

  testWidgets('member detail: remove after confirmation; owner cannot be removed', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.member(AppDemoIds.member));
    expect(find.text('View ID and entrance'), findsOneWidget);
    expect(find.text('Email'), findsNothing, reason: 'no email field in the app');
    await _tap(tester, find.text('Remove from household'));
    await _tap(tester, find.widgetWithText(TextButton, 'Remove'));
    expect(find.text('3 people are linked to this address.'), findsOneWidget);
    expect(h.household.member(AppDemoIds.member), isNull);

    await _tap(tester, find.bySemanticsLabel(RegExp('^Rashid Ali')));
    expect(find.text('Remove from household'), findsNothing);
  });

  testWidgets('edit details: name, relationship, access; empty mobile keeps the number', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.member(AppDemoIds.member));
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Edit details'));
    expect(find.text('Edit details'), findsWidgets);
    expect(find.textContaining('Current number: +91 94•••• 0873.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'As on their ID'), 'Sameera R');
    await _tap(tester, find.bySemanticsLabel('Parent'));
    await _tap(tester, find.bySemanticsLabel('ID only'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));

    expect(find.text('Sameera R'), findsWidgets, reason: 'back on the member page');
    expect(find.text('View ID only'), findsOneWidget);
    final m = h.household.member(AppDemoIds.member)!;
    expect((m.name, m.relation, m.access, m.maskedPhone),
        ('Sameera R', 'Parent', MemberAccess.idOnly, '+91 94•••• 0873'));
    expect(h.household.events.first.title, 'Member details changed');
  });

  testWidgets('edit details: new mobile replaces it (masked); wrong mobile shows the error', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.editMember(AppDemoIds.member));
    await tester.enterText(find.widgetWithText(TextFormField, '98765 43210'), '123');
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.text('Enter a valid 10-digit Indian mobile number.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, '98765 43210'), '9412345678');
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(h.household.member(AppDemoIds.member)!.maskedPhone, '+91 94•••• 5678');
    expect(find.textContaining('9412345678'), findsNothing);
  });

  testWidgets('edit details: the owner cannot change relationship or access', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.editMember('m-owner'));
    expect(find.text('Relationship'), findsNothing);
    expect(find.text('What they can see'), findsNothing);
    expect(find.textContaining('You are the owner'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'As on their ID'), 'Rashid A');
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    final owner = h.household.member('m-owner')!;
    expect(owner.name, 'Rashid A (You)');
    expect(owner.relation, 'Owner');
    expect(owner.access, MemberAccess.idAndEntrance);
  });

  testWidgets('activity: revoke links; navigation started is listed', (tester) async {
    _phone(tester);
    final h = _H();
    h.household.logNavigationStarted(partner: 'Delivery partner', time: '11:05');
    await h.open(tester, AppRoutes.activity);
    expect(find.text('Navigation started'), findsOneWidget);
    expect(find.text('11:05 · Delivery partner opened directions in their maps app'), findsOneWidget);
    expect(find.text('1 active link'), findsOneWidget);
    await _tap(tester, find.text('Revoke all'));
    expect(find.text('No active links'), findsOneWidget);
    expect(find.text('Delivery link revoked by you'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d{1,3}\.\d{4,}')), findsNothing);
  });

  testWidgets('settings: delivery partner access can be withdrawn and restored', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.settings);
    expect(find.textContaining('can see your entrance and open directions'), findsOneWidget);
    await _tap(tester, find.byType(Switch).at(1));
    await _tap(tester, find.text('Turn off'));
    expect(h.session.consentGiven, isFalse);
    expect(find.textContaining('Show on map'), findsOneWidget);
    await _tap(tester, find.byType(Switch).at(1));
    expect(h.session.consentGiven, isTrue);
  });

  testWidgets('settings > language saves Malayalam; Welcome follows', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.settings);
    await _tap(tester, find.bySemanticsLabel('Language, English'));
    await _tap(tester, find.bySemanticsLabel(RegExp('^മലയാളം')));
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(h.session.language, AppLanguage.malayalam);
    expect(find.bySemanticsLabel('Language, മലയാളം'), findsOneWidget);

    await _tap(tester, find.widgetWithText(OutlinedButton, 'Log out'));
    expect(h.session.registered, isFalse);
    expect(find.text('മൂന്ന് ഘട്ടങ്ങളിൽ രജിസ്റ്റർ ചെയ്യൂ'), findsOneWidget);
  });

  testWidgets('settings shows the build label', (tester) async {
    _phone(tester);
    await _H().open(tester, AppRoutes.settings);
    await tester.scrollUntilVisible(find.text(appBuildLabel), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text(appBuildLabel), findsOneWidget);
  });

  testWidgets('settings before registering (/account): no tabs, no activity', (tester) async {
    _phone(tester);
    await _H(registered: false).open(tester, AppRoutes.account);
    expect(find.text('PRIVACY'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.bySemanticsLabel('Access activity'), findsNothing);
  });

  testWidgets('report a wrong location from the ID card', (tester) async {
    _phone(tester);
    final h = _H();
    await h.open(tester, AppRoutes.houseId);
    await _tap(tester, find.bySemanticsLabel('More options'));
    await _tap(tester, find.text('Report a wrong location'));
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send report')).onPressed,
      isNull,
    );
    await _tap(tester, find.bySemanticsLabel('A delivery partner could not find us'));
    await tester.enterText(find.byType(TextField), 'Gate is on the back lane');
    await _tap(tester, find.widgetWithText(FilledButton, 'Send report'));
    expect(h.household.reports.single, 'A delivery partner could not find us: Gate is on the back lane');
    expect(find.text('DIGITAL HOUSE ID'), findsOneWidget);
  });

  final routes = [
    AppRoutes.household,
    AppRoutes.member(AppDemoIds.member),
    AppRoutes.addMember,
    AppRoutes.editMember(AppDemoIds.member),
    AppRoutes.activity,
    AppRoutes.settings,
    AppRoutes.settingsLanguage,
    AppRoutes.reportWrong,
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
