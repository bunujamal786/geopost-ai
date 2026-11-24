import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/photos/photo_capture.dart';
import 'package:geopost_ai/screens/home/home_screen.dart';
import 'package:geopost_ai/screens/register/reg_address_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r7 item 4: About your house — all four fields required, optional gate
/// photo; Home shows "Add gate photo" and a "Gate photo & landmarks" row.

/// 1x1 transparent PNG.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _FakeCamera implements PhotoCapture {
  final sources = <PhotoSource>[];
  @override
  Future<PhotoResult> take({PhotoSource source = PhotoSource.camera}) async {
    sources.add(source);
    return PhotoTaken(_png);
  }
}

class _H {
  final photos = SessionPhotos();
  final camera = _FakeCamera();
  final houses = DemoHouseRepository();
  late final registration = DemoRegistrationRepository(houses: houses)
    ..update((d) => d.confirmedEntrance = demoHouse.entrance);

  Future<void> open(WidgetTester tester, String location, {AppSession? session}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final router = createRouter(
      initialLocation: location,
      session: session ?? AppSession(consentGiven: true),
      house: houses,
      registration: registration,
      reverse: const DemoReverseGeocoder(), // the map has no names here
      camera: camera,
      photos: photos,
      openUrl: (_) async => false,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
    await tester.pumpAndSettle();
  }
}

Finder _f(String name) => find.byKey(ValueKey('address-$name'));

bool _continueEnabled(WidgetTester tester, [String label = 'Continue']) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label)).onPressed != null;

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _fillAll(WidgetTester tester, {String pin = '676121'}) async {
  await tester.enterText(_f('name'), 'Jasmine Villa');
  await tester.enterText(_f('road'), 'Kozhithai Road');
  await tester.enterText(_f('area'), 'Mongam');
  await tester.enterText(_f('pin'), pin);
  await tester.pump();
}

void main() {
  testWidgets('Continue stays disabled until all four fields are valid', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.regAddress);
    expect(find.text('Area / locality'), findsOneWidget);
    expect(_continueEnabled(tester), isFalse);
    expect(find.text(RegAddressScreen.allRequired), findsOneWidget);

    await tester.enterText(_f('name'), 'Jasmine Villa');
    await tester.pump();
    expect(_continueEnabled(tester), isFalse);
    await tester.enterText(_f('road'), 'Kozhithai Road');
    await tester.pump();
    expect(_continueEnabled(tester), isFalse);
    await tester.enterText(_f('area'), 'Mongam');
    await tester.pump();
    expect(_continueEnabled(tester), isFalse);
    await tester.enterText(_f('pin'), '676121');
    await tester.pump();
    expect(_continueEnabled(tester), isTrue);
    expect(find.text(RegAddressScreen.allRequired), findsNothing);

    await tester.enterText(_f('road'), '   ');
    await tester.pump();
    expect(_continueEnabled(tester), isFalse, reason: 'spaces only is empty');
  });

  testWidgets('PIN must be exactly 6 digits', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.regAddress);
    await _fillAll(tester, pin: '67612');
    expect(_continueEnabled(tester), isFalse);
    expect(find.text('Enter a 6-digit PIN code.'), findsOneWidget);
    await tester.enterText(_f('pin'), '6761219');
    await tester.pump();
    final pin = tester.widget<TextField>(_f('pin'));
    expect(pin.controller!.text.length, lessThanOrEqualTo(6));
    await tester.enterText(_f('pin'), '676121');
    await tester.pump();
    expect(_continueEnabled(tester), isTrue);
  });

  testWidgets('a hint shows under an empty field only after it was touched', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.regAddress);
    expect(find.text('Enter the house name or number.'), findsNothing);
    expect(find.text('Enter the road or lane.'), findsNothing);
    // Focus the name, then move on without typing: its hint appears.
    await tester.tap(_f('name'));
    await tester.pump();
    await tester.tap(_f('road'));
    await tester.pump();
    expect(find.text('Enter the house name or number.'), findsOneWidget);
    expect(find.text('Enter the road or lane.'), findsNothing, reason: 'still focused, not left yet');
    expect(find.text('Enter the area or locality.'), findsNothing, reason: 'never touched');
  });

  testWidgets('gate photo is optional: Continue works without it', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.regAddress);
    expect(find.text(RegAddressScreen.gatePhotoLine), findsOneWidget);
    await _fillAll(tester);
    await _tap(tester, find.widgetWithText(FilledButton, 'Continue'));
    expect(find.text('Check your details'), findsOneWidget);
    expect(h.photos.gate, isNull);
  });

  testWidgets('gate photo: Take and Upload, preview, Remove', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.regAddress);
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Take'));
    expect(h.camera.sources, [PhotoSource.camera]);
    expect(h.photos.gate, _png);
    expect(find.byKey(const ValueKey('reg-gate-preview')), findsOneWidget);
    await _tap(tester, find.text('Remove'));
    expect(h.photos.gate, isNull);
    expect(find.byKey(const ValueKey('reg-gate-preview')), findsNothing);
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Upload'));
    expect(h.camera.sources.last, PhotoSource.gallery);
    expect(h.photos.gate, isNotNull);
  });

  testWidgets('a photo added here shows on Photo and landmarks (same house)', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.regAddress);
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Take'));
    // Same SessionPhotos, now as a registered resident on Photo and landmarks.
    final router = createRouter(
      initialLocation: AppRoutes.photo,
      session: AppSession.registeredDemo(),
      house: h.houses,
      camera: h.camera,
      photos: h.photos,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
    await tester.pumpAndSettle();
    final thumb = find.byKey(const ValueKey('gate-thumb'));
    expect(find.descendant(of: thumb, matching: find.byType(Image)), findsOneWidget);
    expect(find.text('Added · tap a button to replace'), findsOneWidget);
  });

  testWidgets('Home: skipped photo shows "Add gate photo" (48 px) that opens Photo', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.home, session: AppSession.registeredDemo());
    final add = find.byKey(const ValueKey('home-add-gate-photo'));
    expect(find.text(HomeScreen.addGatePhoto), findsOneWidget);
    expect(tester.getSize(add).height, greaterThanOrEqualTo(48));
    await _tap(tester, add);
    expect(find.text('Help them find you'), findsOneWidget);
  });

  testWidgets('Home: "Gate photo & landmarks" row; no "Add gate photo" once a photo exists', (tester) async {
    final h = _H()..photos.gate = _png;
    await h.open(tester, AppRoutes.home, session: AppSession.registeredDemo());
    expect(find.text(HomeScreen.addGatePhoto), findsNothing);
    final row = find.byKey(const ValueKey('home-photo-row'));
    expect(find.text(HomeScreen.photoRow), findsOneWidget);
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    await _tap(tester, row);
    expect(find.text('Help them find you'), findsOneWidget);
  });

  testWidgets('Edit house details: same required rules, no gate photo section', (tester) async {
    final h = _H();
    await h.open(tester, AppRoutes.houseId, session: AppSession.registeredDemo());
    await _tap(tester, find.bySemanticsLabel('More options'));
    await _tap(tester, find.text('Edit house details'));
    expect(find.text('About your house'), findsOneWidget);
    expect(find.text(RegAddressScreen.gatePhotoLine), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Take'), findsNothing);
    expect(_continueEnabled(tester, 'Save changes'), isTrue);
    await tester.enterText(_f('area'), '');
    await tester.pump();
    expect(_continueEnabled(tester, 'Save changes'), isFalse);
    expect(find.text('Enter the area or locality.'), findsOneWidget);
  });
}
