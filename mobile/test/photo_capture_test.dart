import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/photos/photo_capture.dart';

/// Photos stay in memory for the session only (r4). Screen tests:
/// test/photo_screen_test.dart (gate/house) and test/delivery_proof_test.dart.

final _bytes = Uint8List.fromList(const [1, 2, 3]);

void main() {
  test('photos are kept in memory only, per session', () {
    final photos = SessionPhotos();
    expect(photos.gate, isNull);
    expect(photos.house, isNull);
    photos.gate = _bytes;
    photos.house = _bytes;
    photos.setProof('j-demo-01', _bytes);
    expect(photos.gate, same(_bytes));
    expect(photos.house, same(_bytes));
    expect(photos.proofFor('j-demo-01'), same(_bytes));
    expect(SessionPhotos().gate, isNull, reason: 'a new session starts empty');
  });

  test('every non-photo result has a short message', () {
    expect(PhotoCopy.messageFor(const PhotoCancelled()), PhotoCopy.cancelled);
    expect(PhotoCopy.messageFor(const PhotoFailed()), PhotoCopy.failed);
    expect(PhotoCopy.messageFor(const PhotoUnsupported()), PhotoCopy.unsupported);
    expect(PhotoCopy.messageFor(PhotoTaken(_bytes)), isNull);
  });
}
