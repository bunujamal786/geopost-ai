import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/photos/photo_capture.dart';
import 'package:geopost_ai/screens/home/photo_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r5 item 10: Photo and landmarks, design option B.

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
  _FakeCamera(this.result);
  PhotoResult result;
  final sources = <PhotoSource>[];
  @override
  Future<PhotoResult> take({PhotoSource source = PhotoSource.camera}) async {
    sources.add(source);
    return result;
  }
}

Future<DemoHouseRepository> _open(WidgetTester tester, PhotoCapture camera) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final house = DemoHouseRepository();
  final router = createRouter(
    initialLocation: AppRoutes.photo,
    house: house,
    session: AppSession.registeredDemo(),
    camera: camera,
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
  return house;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('layout: preview, n of 3, two photo rows, chips, Save and privacy note', (tester) async {
    await _open(tester, _FakeCamera(PhotoTaken(_png)));
    expect(find.text('PREVIEW · LAST 50 METRES'), findsOneWidget);
    expect(find.text(PhotoScreen.noGatePhoto), findsOneWidget);
    expect(find.text('1 of 3 done'), findsOneWidget, reason: 'demo has landmarks only');
    expect(find.text('Gate photo'), findsOneWidget);
    expect(find.text('Main photo · needed'), findsOneWidget);
    expect(find.text('House photo'), findsOneWidget);
    expect(find.text('Optional'), findsOneWidget);
    for (final t in ['Take gate photo', 'Upload gate photo from gallery', 'Take house photo', 'Upload house photo from gallery']) {
      expect(find.byTooltip(t), findsOneWidget);
      expect(tester.getSize(find.byTooltip(t)).height, greaterThanOrEqualTo(48));
    }
    for (final s in PhotoScreen.suggestions) {
      expect(find.bySemanticsLabel(RegExp('^(Add|Remove) ${RegExp.escape(s)}\$')), findsOneWidget);
    }
    expect(find.text('Save'), findsOneWidget);
    expect(find.text(PhotoScreen.privacyNote), findsOneWidget);
  });

  testWidgets('take gate photo (camera): preview updates live, row says Added, 2 of 3', (tester) async {
    final cam = _FakeCamera(PhotoTaken(_png));
    await _open(tester, cam);
    await _tap(tester, find.byTooltip('Take gate photo'));
    expect(cam.sources, [PhotoSource.camera]);
    expect(find.byKey(const ValueKey('preview-gate')), findsOneWidget);
    expect(find.text(PhotoScreen.noGatePhoto), findsNothing);
    expect(find.text('Added · tap a button to replace'), findsOneWidget);
    expect(find.text('2 of 3 done'), findsOneWidget);
  });

  testWidgets('upload house photo (gallery): small inset in the preview', (tester) async {
    final cam = _FakeCamera(PhotoTaken(_png));
    await _open(tester, cam);
    await _tap(tester, find.byTooltip('Upload house photo from gallery'));
    expect(cam.sources, [PhotoSource.gallery]);
    expect(find.byKey(const ValueKey('preview-house')), findsOneWidget);
    await _tap(tester, find.byTooltip('Upload gate photo from gallery'));
    expect(find.text('3 of 3 done'), findsOneWidget);
  });

  for (final (name, result, message) in [
    ('cancelled', const PhotoCancelled(), PhotoCopy.cancelled),
    ('failed', const PhotoFailed(), PhotoCopy.failed),
    ('unsupported type', const PhotoUnsupported(), PhotoCopy.unsupported),
  ]) {
    testWidgets('$name: short message, nothing kept', (tester) async {
      await _open(tester, _FakeCamera(result));
      await _tap(tester, find.byTooltip('Take gate photo'));
      expect(find.text(message), findsOneWidget);
      expect(find.text(PhotoScreen.noGatePhoto), findsOneWidget);
      await _tap(tester, find.byTooltip('Upload house photo from gallery'));
      expect(find.byKey(const ValueKey('preview-house')), findsNothing);
    });
  }

  testWidgets('landmark chips: tap to add, tap again to remove; preview follows', (tester) async {
    await _open(tester, _FakeCamera(const PhotoCancelled()));
    expect(find.bySemanticsLabel('Remove Blue gate'), findsOneWidget, reason: 'demo landmark');
    await _tap(tester, find.bySemanticsLabel('Add Tea shop'));
    expect(find.bySemanticsLabel('Remove Tea shop'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('preview-landmarks')), matching: find.text('Tea shop')), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Remove Tea shop'));
    expect(find.bySemanticsLabel('Add Tea shop'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('preview-landmarks')), matching: find.text('Tea shop')), findsNothing);
  });

  testWidgets('type your own landmark still works; Save stores the list', (tester) async {
    final house = await _open(tester, _FakeCamera(const PhotoCancelled()));
    await tester.enterText(find.byType(TextField), 'Red wall');
    await _tap(tester, find.byTooltip('Add landmark'));
    await _tap(tester, find.bySemanticsLabel('Add Big mango tree'));
    await _tap(tester, find.text('Save'));
    expect(house.landmarks, containsAll(['Red wall', 'Big mango tree', 'Blue gate']));
  });
}
