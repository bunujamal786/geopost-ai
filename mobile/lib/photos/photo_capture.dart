import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import 'image_metadata.dart';

/// Result of asking the camera for one photo.
sealed class PhotoResult {
  const PhotoResult();
}

class PhotoTaken extends PhotoResult {
  const PhotoTaken(this.bytes);
  final Uint8List bytes;
}

class PhotoCancelled extends PhotoResult {
  const PhotoCancelled();
}

class PhotoFailed extends PhotoResult {
  const PhotoFailed();
}

/// The photo is not a JPEG or PNG, so its metadata cannot be removed; it is
/// not kept.
class PhotoUnsupported extends PhotoResult {
  const PhotoUnsupported();
}

enum PhotoSource { camera, gallery }

/// Takes one photo with the phone camera, or picks one from the gallery.
/// Faked in tests. Real implementations must return metadata-free bytes.
abstract interface class PhotoCapture {
  Future<PhotoResult> take({PhotoSource source = PhotoSource.camera});
}

/// Short messages shown after a cancelled or failed photo.
abstract final class PhotoCopy {
  static const cancelled = 'No photo taken.';
  static const failed = 'Could not open the camera. Try again.';
  static const sessionOnly =
      'Kept on this phone for this session only. Not uploaded.';
  /// Server mode (A2): the gate photo is uploaded with the house.
  static const onServer = 'Sent to the test server with your house.';
  static const unsupported = 'This photo type cannot be used. Choose a JPEG or PNG photo.';

  /// Short message for a result that is not a photo (null for a photo).
  static String? messageFor(PhotoResult r) => switch (r) {
    PhotoTaken() => null,
    PhotoCancelled() => cancelled,
    PhotoFailed() => failed,
    PhotoUnsupported() => unsupported,
  };
}

/// Camera or gallery via the image_picker package (owner-approved, r4).
///
/// Privacy:
/// - image_picker does NOT remove metadata (on Android it copies the GPS
///   EXIF tags into the resized file), so every photo goes through
///   [stripImageMetadata] before it is kept. Photos that cannot be cleaned
///   (not JPEG/PNG) are refused.
/// - The photo is read into memory and the picker's own temporary copy is
///   deleted straight away. Nothing is uploaded, stored or logged (errors
///   are swallowed without printing anything about the photo).
class ImagePickerCapture implements PhotoCapture {
  const ImagePickerCapture();

  @override
  Future<PhotoResult> take({PhotoSource source = PhotoSource.camera}) async {
    try {
      final file = await ImagePicker().pickImage(
        source: source == PhotoSource.camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 80,
        requestFullMetadata: false,
      );
      if (file == null) return const PhotoCancelled();
      final bytes = await file.readAsBytes();
      // Delete only the picker's temporary copy (cache/tmp), never an
      // original in the gallery.
      if (!kIsWeb && (file.path.contains('/cache/') || file.path.contains('/tmp/'))) {
        try {
          await File(file.path).delete();
        } catch (_) {
          // The OS clears the picker's cache folder anyway.
        }
      }
      final clean = stripImageMetadata(bytes);
      if (clean == null) return const PhotoUnsupported();
      return PhotoTaken(clean);
    } catch (_) {
      return const PhotoFailed();
    }
  }
}

/// Photos taken this session, in memory only. Gone when the app closes.
class SessionPhotos extends ChangeNotifier {
  Uint8List? _gate;
  Uint8List? _house;
  final Map<String, Uint8List> _proof = {};

  /// Main photo: the resident's gate (shown first to delivery partners).
  Uint8List? get gate => _gate;
  set gate(Uint8List? bytes) {
    _gate = bytes;
    notifyListeners();
  }

  /// Optional photo of the house.
  Uint8List? get house => _house;
  set house(Uint8List? bytes) {
    _house = bytes;
    notifyListeners();
  }

  Uint8List? proofFor(String jobId) => _proof[jobId];
  void setProof(String jobId, Uint8List bytes) {
    _proof[jobId] = bytes;
    notifyListeners();
  }
}
