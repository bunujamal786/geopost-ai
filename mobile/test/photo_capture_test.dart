import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/photos/photo_capture.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r4: gate photo and delivery Proof photo use the phone camera
/// (image_picker, faked here). Photos stay in memory for the session only.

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
  int calls = 0;
  @override
  Future<PhotoResult> take() async {
    calls++;
    return result;
  }
}

Future<void> _open(
  WidgetTester tester,
  String location,
  PhotoCapture camera, {
  AppSession? session,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final router = createRouter(
    initialLocation: location,
    house: DemoHouseRepository(),
    session: session ?? AppSession.registeredDemo(),
    camera: camera,
    openUrl: (_) async => false,
  );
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

void main() {
  group('Gate photo (Photo and landmarks)', () {
    testWidgets('photo taken: shown on screen, session-only note, Retake', (tester) async {
      final camera = _FakeCamera(PhotoTaken(_png));
      await _open(tester, AppRoutes.photo, camera);
      expect(find.byKey(const ValueKey('gate-photo')), findsNothing);
      await _tap(tester, find.text('Take a photo'));
      expect(camera.calls, 1);
      expect(find.byKey(const ValueKey('gate-photo')), findsOneWidget);
      expect(find.text(PhotoCopy.sessionOnly), findsOneWidget);
      expect(find.text('Retake photo'), findsOneWidget);
      expect(find.text(PhotoCopy.cancelled), findsNothing);
      expect(find.text(PhotoCopy.failed), findsNothing);
    });

    testWidgets('cancelled: short message, no photo', (tester) async {
      await _open(tester, AppRoutes.photo, _FakeCamera(const PhotoCancelled()));
      await _tap(tester, find.text('Take a photo'));
      expect(find.text(PhotoCopy.cancelled), findsOneWidget);
      expect(find.byKey(const ValueKey('gate-photo')), findsNothing);
      expect(find.text('Take a photo'), findsOneWidget);
    });

    testWidgets('failed: short message, no photo', (tester) async {
      await _open(tester, AppRoutes.photo, _FakeCamera(const PhotoFailed()));
      await _tap(tester, find.text('Take a photo'));
      expect(find.text(PhotoCopy.failed), findsOneWidget);
      expect(find.byKey(const ValueKey('gate-photo')), findsNothing);
    });

    testWidgets('a cancelled retake keeps the earlier photo', (tester) async {
      final camera = _FakeCamera(PhotoTaken(_png));
      await _open(tester, AppRoutes.photo, camera);
      await _tap(tester, find.text('Take a photo'));
      camera.result = const PhotoCancelled();
      await _tap(tester, find.text('Retake photo'));
      expect(find.byKey(const ValueKey('gate-photo')), findsOneWidget);
      expect(find.text(PhotoCopy.cancelled), findsOneWidget);
    });
  });

  group('Delivery Proof photo', () {
    Future<void> openProof(WidgetTester tester, PhotoCapture camera) async {
      await _open(tester, AppRoutes.proof('j-demo-01'), camera, session: AppSession());
      await _tap(tester, find.text('Photo'));
    }

    testWidgets('photo taken: shown, session-only note, Retake', (tester) async {
      final camera = _FakeCamera(PhotoTaken(_png));
      await openProof(tester, camera);
      await _tap(tester, find.text('Take a photo'));
      expect(camera.calls, 1);
      expect(find.byKey(const ValueKey('proof-photo')), findsOneWidget);
      expect(find.text(PhotoCopy.sessionOnly), findsOneWidget);
      expect(find.text('Retake photo'), findsOneWidget);
    });

    testWidgets('cancelled: short message, no photo', (tester) async {
      await openProof(tester, _FakeCamera(const PhotoCancelled()));
      await _tap(tester, find.text('Take a photo'));
      expect(find.text(PhotoCopy.cancelled), findsOneWidget);
      expect(find.byKey(const ValueKey('proof-photo')), findsNothing);
    });

    testWidgets('failed: short message, no photo', (tester) async {
      await openProof(tester, _FakeCamera(const PhotoFailed()));
      await _tap(tester, find.text('Take a photo'));
      expect(find.text(PhotoCopy.failed), findsOneWidget);
      expect(find.byKey(const ValueKey('proof-photo')), findsNothing);
    });
  });

  test('photos are kept in memory only, per session', () {
    final photos = SessionPhotos();
    expect(photos.gate, isNull);
    photos.gate = _png;
    photos.setProof('j-demo-01', _png);
    expect(photos.gate, same(_png));
    expect(photos.proofFor('j-demo-01'), same(_png));
    expect(SessionPhotos().gate, isNull, reason: 'a new session starts empty');
  });
}
