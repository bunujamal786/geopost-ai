import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/registration_repository.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r6 item 2: the resident's OWN forms offer the phone's autofill
/// suggestions, and the app never asks Android to SAVE autofill data.

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<void> _open(
  WidgetTester tester,
  String location, {
  AppSession? session,
  RegistrationRepository? registration,
  ReverseGeocoder? reverse,
}) async {
  final router = createRouter(
    initialLocation: location,
    session: session ?? AppSession(consentGiven: true, registered: true),
    registration: registration,
    reverse: reverse,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
}

/// The EditableText inside the text field whose hint or label is [text].
EditableText _editable(WidgetTester tester, String text) => tester.widget<EditableText>(
  find.descendant(
    of: find.ancestor(of: find.text(text), matching: find.byType(TextField)).first,
    matching: find.byType(EditableText),
  ),
);

/// Every TextInput.finishAutofillContext call sent to the platform must say
/// shouldSave: false.
void _expectNoAutofillSave(WidgetTester tester) {
  for (final call in tester.testTextInput.log) {
    if (call.method == 'TextInput.finishAutofillContext') {
      expect(call.arguments, isFalse, reason: 'finishAutofillContext(shouldSave: true) was sent');
    }
  }
}

/// Leaves the screen (disposing its AutofillGroup) and checks no save request.
Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
  _expectNoAutofillSave(tester);
}

void main() {
  testWidgets('Login (resident): mobile has the national phone hint inside an AutofillGroup', (tester) async {
    _phone(tester);
    await _open(tester, AppRoutes.login, session: AppSession());
    final mobile = _editable(tester, '98765 43210');
    expect(mobile.autofillHints, [AutofillHints.telephoneNumberNational]);
    expect(find.ancestor(of: find.byWidget(mobile), matching: find.byType(AutofillGroup)), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('Login (partner): mobile has the national phone hint inside an AutofillGroup', (tester) async {
    _phone(tester);
    await _open(tester, '${AppRoutes.login}?as=partner', session: AppSession());
    expect(find.text('Delivery partner sign in'), findsOneWidget);
    final mobile = _editable(tester, '98765 43210');
    expect(mobile.autofillHints, [AutofillHints.telephoneNumberNational]);
    expect(find.ancestor(of: find.byWidget(mobile), matching: find.byType(AutofillGroup)), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('Otp: code has the one-time-code hint inside an AutofillGroup', (tester) async {
    _phone(tester);
    await _open(tester, AppRoutes.otp, session: AppSession());
    final code = _editable(tester, '6-digit code');
    expect(code.autofillHints, [AutofillHints.oneTimeCode]);
    expect(find.ancestor(of: find.byWidget(code), matching: find.byType(AutofillGroup)), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('Profile details: name has the name hint inside an AutofillGroup', (tester) async {
    _phone(tester);
    await _open(tester, AppRoutes.settingsProfile);
    final name = tester.widget<EditableText>(
      find.descendant(of: find.byKey(const ValueKey('profile-name')), matching: find.byType(EditableText)),
    );
    expect(name.autofillHints, [AutofillHints.name]);
    expect(find.ancestor(of: find.byWidget(name), matching: find.byType(AutofillGroup)), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('About your house, map empty: road/area/PIN hints, house name none', (tester) async {
    _phone(tester);
    final registration = DemoRegistrationRepository(houses: DemoHouseRepository())
      ..update((d) => d.confirmedEntrance = demoHouse.entrance);
    await _open(
      tester,
      AppRoutes.regAddress,
      session: AppSession(consentGiven: true),
      registration: registration,
      reverse: const DemoReverseGeocoder(), // the map has no names here
    );
    expect(_editable(tester, 'Kozhithai Road').autofillHints, [AutofillHints.streetAddressLine1]);
    expect(_editable(tester, 'Mongam').autofillHints, [AutofillHints.streetAddressLine2]);
    expect(_editable(tester, '676121').autofillHints, [AutofillHints.postalCode]);
    expect(_editable(tester, 'Rose Cottage').autofillHints ?? const <String>[], isEmpty);
    expect(_editable(tester, 'India Post, Olamathil').autofillHints ?? const <String>[], isEmpty);
    expect(
      find.ancestor(of: find.byWidget(_editable(tester, 'Kozhithai Road')), matching: find.byType(AutofillGroup)),
      findsOneWidget,
    );
    await _leave(tester);
  });

  testWidgets('About your house, map filled: pre-filled fields offer no autofill (map wins)', (tester) async {
    _phone(tester);
    final registration = DemoRegistrationRepository(houses: DemoHouseRepository())
      ..update((d) => d.confirmedEntrance = demoHouse.entrance);
    await _open(
      tester,
      AppRoutes.regAddress,
      session: AppSession(consentGiven: true),
      registration: registration,
      reverse: const DemoReverseGeocoder(PlaceAddress(road: 'Kozhithai Road', area: 'Mongam', postcode: '')),
    );
    final editables = tester.widgetList<EditableText>(find.byType(EditableText)).toList();
    final byText = {for (final e in editables) e.controller.text: e};
    expect(byText['Kozhithai Road']!.autofillHints ?? const <String>[], isEmpty);
    expect(byText['Mongam']!.autofillHints ?? const <String>[], isEmpty);
    // PIN stayed empty, so autofill may help there.
    expect(_editable(tester, '676121').autofillHints, [AutofillHints.postalCode]);
    await _leave(tester);
  });

  test('no code path asks Android to save autofill data', () {
    final calls = RegExp(r'finishAutofillContext\s*\(([^)]*)\)');
    final groups = RegExp(r'AutofillGroup\s*\(');
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final src = file.readAsStringSync();
      for (final m in calls.allMatches(src)) {
        // The default is shouldSave: true, so it must be written as false.
        expect(m.group(1), contains('shouldSave: false'), reason: file.path);
      }
      // AutofillGroup's default dispose action commits (saves): every group
      // must cancel instead.
      final n = groups.allMatches(src).length;
      expect(
        'onDisposeAction: AutofillContextAction.cancel'.allMatches(src).length,
        n,
        reason: '${file.path}: every AutofillGroup must use onDisposeAction: cancel',
      );
    }
  });
}
