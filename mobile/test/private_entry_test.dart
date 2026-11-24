import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r6 item 3: forms about OTHER people (Add member, Edit member) and every
/// delivery-partner text field offer no autofill, and the keyboard must not
/// learn what is typed (customer names and phone numbers).

Future<void> _open(WidgetTester tester, String location) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final router = createRouter(
    initialLocation: location,
    session: AppSession(consentGiven: true, registered: true),
    household: DemoHouseholdRepository(),
    delivery: DemoDeliveryRepository()..lastLabel = DemoDeliveryRepository.demoLabel,
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
}

/// Every text field on the screen: no hint, no suggestions, no autocorrect,
/// no personalised keyboard learning.
void _expectPrivate(WidgetTester tester, {required int fields}) {
  final editables = tester.widgetList<EditableText>(find.byType(EditableText)).toList();
  expect(editables, hasLength(fields));
  for (final e in editables) {
    final reason = 'field with text "${e.controller.text}"';
    // TextField defaults to an empty list, TextFormField to null: both mean none.
    expect(e.autofillHints ?? const <String>[], isEmpty, reason: reason);
    expect(e.enableSuggestions, isFalse, reason: reason);
    expect(e.autocorrect, isFalse, reason: reason);
    expect(e.enableIMEPersonalizedLearning, isFalse, reason: reason);
  }
}

void main() {
  testWidgets('Add member: name and mobile are private', (tester) async {
    await _open(tester, AppRoutes.addMember);
    expect(find.text('Add a member'), findsOneWidget);
    _expectPrivate(tester, fields: 2);
  });

  testWidgets('Edit member details: name and mobile are private', (tester) async {
    await _open(tester, AppRoutes.editMember(AppRoutes.demoMemberId));
    expect(find.text('Edit details'), findsOneWidget);
    _expectPrivate(tester, fields: 2);
  });

  testWidgets('Delivery Search box is private', (tester) async {
    await _open(tester, AppRoutes.deliverySearch);
    _expectPrivate(tester, fields: 1);
  });

  testWidgets('What we read: all five edit fields are private', (tester) async {
    await _open(tester, AppRoutes.labelRead);
    _expectPrivate(tester, fields: 5);
  });

  testWidgets('Today and Scan have no text field of their own (they open Search)', (tester) async {
    await _open(tester, AppRoutes.deliveryList);
    expect(find.byType(EditableText), findsNothing);
    await _open(tester, AppRoutes.scanLabel);
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('Proof has no text field (photo and choices only)', (tester) async {
    await _open(tester, AppRoutes.proof(AppRoutes.demoJobId));
    expect(find.text('1. Photo of the parcel at the gate'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });
}
