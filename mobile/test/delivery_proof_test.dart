import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/delivery_repository.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/photos/photo_capture.dart';
import 'package:geopost_ai/screens/delivery/delivery_house_screens.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:geopost_ai/theme/geopost_tokens.dart';

/// r5 item 8: Proof, photo REQUIRED.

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
  final PhotoResult result;
  final sources = <PhotoSource>[];
  @override
  Future<PhotoResult> take({PhotoSource source = PhotoSource.camera}) async {
    sources.add(source);
    return result;
  }
}

Future<DemoDeliveryRepository> _open(WidgetTester tester, PhotoCapture camera) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final delivery = DemoDeliveryRepository();
  final router = createRouter(
    initialLocation: AppRoutes.proof('j-demo-01'),
    session: AppSession(),
    delivery: delivery,
    camera: camera,
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
  return delivery;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Finder get _complete => find.widgetWithText(FilledButton, 'Complete delivery');

void main() {
  testWidgets('steps 1 and 2; Resident pre-selected; Complete disabled until a photo', (tester) async {
    await _open(tester, _FakeCamera(PhotoTaken(_png)));
    expect(find.text('1. Photo of the parcel at the gate'), findsOneWidget);
    expect(find.text('2. Handed to'), findsOneWidget);
    for (final m in HandoverMethod.values) {
      expect(find.text(m.label), findsOneWidget);
    }
    expect(tester.getSemantics(find.bySemanticsLabel('Resident')), isSemantics(isSelected: true));
    expect(tester.getSemantics(find.bySemanticsLabel('Neighbour')), isSemantics(isSelected: false));
    expect(tester.widget<FilledButton>(_complete).onPressed, isNull);
    expect(find.text(ProofScreen.photoFirst), findsOneWidget);
    expect(tester.getSize(_complete).height, GeoSizes.mainButtonHeight);
  });

  testWidgets('photo -> Complete -> Today; parcel Done; access ends', (tester) async {
    final cam = _FakeCamera(PhotoTaken(_png));
    final d = await _open(tester, cam);
    await _tap(tester, find.text('Take photo'));
    expect(cam.sources, [PhotoSource.camera]);
    expect(find.byKey(const ValueKey('proof-photo')), findsOneWidget);
    expect(find.text(ProofScreen.photoFirst), findsNothing);
    await _tap(tester, find.text('Neighbour'));
    await _tap(tester, _complete);
    expect(find.text('Your deliveries'), findsOneWidget);
    expect(find.text('Delivery completed. Your access to this entrance has ended.'), findsOneWidget);
    expect(d.job('j-demo-01')!.status, JobStatus.done);
    expect(d.job('j-demo-01')!.isOpen, isFalse, reason: 'entrance access ended');
    expect(d.history.first.outcome, 'Left with a neighbour · photo taken');
    expect(find.text('3 of 6 done'), findsOneWidget);
  });

  for (final (name, result, message) in [
    ('cancelled', const PhotoCancelled(), PhotoCopy.cancelled),
    ('failed', const PhotoFailed(), PhotoCopy.failed),
  ]) {
    testWidgets('$name photo: message, still disabled', (tester) async {
      await _open(tester, _FakeCamera(result));
      await _tap(tester, find.text('Take photo'));
      expect(find.text(message), findsOneWidget);
      expect(tester.widget<FilledButton>(_complete).onPressed, isNull);
    });
  }
}
