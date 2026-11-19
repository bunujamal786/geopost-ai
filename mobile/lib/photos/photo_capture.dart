import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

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

/// Takes one photo with the phone camera. Faked in tests.
abstract interface class PhotoCapture {
  Future<PhotoResult> take();
}

/// Short messages shown after a cancelled or failed photo.
abstract final class PhotoCopy {
  static const cancelled = 'No photo taken.';
  static const failed = 'Could not open the camera. Try again.';
  static const sessionOnly =
      'Kept on this phone for this session only. Not uploaded.';
}

/// Camera via the image_picker package (owner-approved, r4).
///
/// Privacy: the photo is read into memory and the temporary file the picker
/// wrote is deleted straight away. Nothing is uploaded, stored or logged
/// (errors are swallowed without printing anything about the photo).
class ImagePickerCapture implements PhotoCapture {
  const ImagePickerCapture();

  @override
  Future<PhotoResult> take() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 80,
      );
      if (file == null) return const PhotoCancelled();
      final bytes = await file.readAsBytes();
      if (!kIsWeb) {
        try {
          await File(file.path).delete();
        } catch (_) {
          // The OS clears the picker's cache folder anyway.
        }
      }
      return PhotoTaken(bytes);
    } catch (_) {
      return const PhotoFailed();
    }
  }
}

/// Photos taken this session, in memory only. Gone when the app closes.
class SessionPhotos extends ChangeNotifier {
  Uint8List? _gate;
  final Map<String, Uint8List> _proof = {};

  Uint8List? get gate => _gate;
  set gate(Uint8List? bytes) {
    _gate = bytes;
    notifyListeners();
  }

  Uint8List? proofFor(String jobId) => _proof[jobId];
  void setProof(String jobId, Uint8List bytes) {
    _proof[jobId] = bytes;
    notifyListeners();
  }
}
