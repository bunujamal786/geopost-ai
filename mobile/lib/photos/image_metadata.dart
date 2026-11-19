/// Removes metadata (EXIF, GPS, XMP, comments, maker trailers) from photos
/// before the app keeps them (r5 item 10). Pure Dart, no package.
///
/// Why: image_picker does NOT remove metadata. On Android its resizer copies
/// the EXIF tags, including all GPS tags, into the resized file
/// (ExifDataCopier); on iOS it keeps the image metadata. So the app strips it
/// itself, for camera AND gallery photos.
///
/// - JPEG: keeps only what is needed to draw the image (quantisation and
///   Huffman tables, frame and scan headers, the JFIF header, an ICC colour
///   profile and the Adobe colour marker). Drops every other APPn segment
///   (EXIF/GPS, XMP, maker notes, MPF), comments, and anything after the end
///   marker (e.g. Samsung trailers, motion-photo video). The EXIF orientation
///   is kept as a new minimal EXIF block that holds ONLY the orientation, so
///   portrait photos are not shown sideways.
/// - PNG: keeps only the image chunks (IHDR, PLTE, IDAT, IEND) and colour
///   chunks (tRNS, gAMA, cHRM, sRGB, iCCP, sBIT, bKGD, pHYs). Drops eXIf,
///   text, time and every unknown chunk.
/// - Anything else (HEIC, WebP, GIF, broken files) returns null: the app
///   refuses it rather than keep a photo it cannot clean.
library;

import 'dart:typed_data';

enum ImageKind { jpeg, png, other }

ImageKind imageKind(Uint8List b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return ImageKind.jpeg;
  const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (b.length >= 8 && List.generate(8, (i) => b[i] == png[i]).every((x) => x)) return ImageKind.png;
  return ImageKind.other;
}

/// The cleaned photo, or null if it is not a JPEG/PNG or cannot be parsed.
Uint8List? stripImageMetadata(Uint8List bytes) => switch (imageKind(bytes)) {
  ImageKind.jpeg => _stripJpeg(bytes),
  ImageKind.png => _stripPng(bytes),
  ImageKind.other => null,
};

bool _startsWith(Uint8List b, int offset, int end, String ascii) {
  if (end - offset < ascii.length) return false;
  for (var i = 0; i < ascii.length; i++) {
    if (b[offset + i] != ascii.codeUnitAt(i)) return false;
  }
  return true;
}

/// EXIF orientation (1-8) from a JPEG, or null if there is none.
int? jpegOrientation(Uint8List b) {
  if (imageKind(b) != ImageKind.jpeg) return null;
  var i = 2;
  while (i + 4 <= b.length) {
    if (b[i] != 0xFF) return null;
    final marker = b[i + 1];
    if (marker == 0xDA || marker == 0xD9) return null;
    final len = (b[i + 2] << 8) | b[i + 3];
    if (len < 2 || i + 2 + len > b.length) return null;
    final start = i + 4;
    final end = i + 2 + len;
    if (marker == 0xE1 && _startsWith(b, start, end, 'Exif\u0000\u0000')) {
      return _tiffOrientation(b, start + 6, end);
    }
    i = end;
  }
  return null;
}

int? _tiffOrientation(Uint8List b, int t, int end) {
  if (end - t < 8) return null;
  final little = b[t] == 0x49 && b[t + 1] == 0x49; // "II"
  final big = b[t] == 0x4D && b[t + 1] == 0x4D; // "MM"
  if (!little && !big) return null;
  int u16(int o) => little ? b[o] | (b[o + 1] << 8) : (b[o] << 8) | b[o + 1];
  int u32(int o) => little
      ? b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)
      : (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  final ifd = t + u32(t + 4);
  if (ifd + 2 > end) return null;
  final count = u16(ifd);
  for (var k = 0; k < count; k++) {
    final e = ifd + 2 + 12 * k;
    if (e + 12 > end) return null;
    if (u16(e) == 0x0112) {
      final v = u16(e + 8);
      return v >= 1 && v <= 8 ? v : null;
    }
  }
  return null;
}

/// APP1 segment with a minimal EXIF block holding ONLY the orientation.
List<int> _orientationApp1(int orientation) => [
  0xFF, 0xE1, 0x00, 0x22, // APP1, length 34
  0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // "Exif\0\0"
  0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, // TIFF big-endian, IFD0 at 8
  0x00, 0x01, // one entry
  0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, // Orientation, SHORT, 1
  0x00, orientation, 0x00, 0x00, // value
  0x00, 0x00, 0x00, 0x00, // no next IFD
];

Uint8List? _stripJpeg(Uint8List b) {
  final out = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
  final orientation = jpegOrientation(b);
  if (orientation != null && orientation != 1) out.add(_orientationApp1(orientation));
  var i = 2;
  while (i < b.length) {
    if (b[i] != 0xFF) return null;
    while (i < b.length && b[i] == 0xFF) {
      i++; // fill bytes
    }
    if (i >= b.length) return null;
    final marker = b[i++];
    if (marker == 0xD9) {
      out.add(const [0xFF, 0xD9]);
      return out.toBytes(); // anything after the end marker is dropped
    }
    if ((marker >= 0xD0 && marker <= 0xD7) || marker == 0x01) {
      out.add([0xFF, marker]);
      continue;
    }
    if (i + 2 > b.length) return null;
    final len = (b[i] << 8) | b[i + 1];
    if (len < 2 || i + len > b.length) return null;
    final start = i + 2;
    final end = i + len;
    final bool keep;
    if (marker == 0xE0) {
      keep = _startsWith(b, start, end, 'JFIF\u0000');
    } else if (marker == 0xE2) {
      keep = _startsWith(b, start, end, 'ICC_PROFILE\u0000');
    } else if (marker == 0xEE) {
      keep = _startsWith(b, start, end, 'Adobe');
    } else if (marker >= 0xE0 && marker <= 0xEF) {
      keep = false; // EXIF/GPS, XMP, MPF, maker data
    } else if (marker == 0xFE) {
      keep = false; // comment
    } else {
      keep = true; // tables, frame, scan, restart interval
    }
    if (keep) {
      out
        ..add([0xFF, marker])
        ..add(Uint8List.sublistView(b, i, end));
    }
    i = end;
    if (marker == 0xDA) {
      // Entropy-coded data runs until a marker that is not a stuffed 0x00
      // or a restart marker.
      var j = i;
      while (j + 1 < b.length && !(b[j] == 0xFF && b[j + 1] != 0x00 && (b[j + 1] < 0xD0 || b[j + 1] > 0xD7))) {
        j++;
      }
      if (j + 1 >= b.length) {
        // No end marker: keep the image data and close the file.
        out
          ..add(Uint8List.sublistView(b, i, b.length))
          ..add(const [0xFF, 0xD9]);
        return out.toBytes();
      }
      out.add(Uint8List.sublistView(b, i, j));
      i = j;
    }
  }
  return null;
}

const _pngKeep = {'IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS', 'gAMA', 'cHRM', 'sRGB', 'iCCP', 'sBIT', 'bKGD', 'pHYs'};

Uint8List? _stripPng(Uint8List b) {
  final out = BytesBuilder(copy: false)..add(Uint8List.sublistView(b, 0, 8));
  var i = 8;
  while (i + 12 <= b.length) {
    final len = (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];
    if (len < 0 || i + 12 + len > b.length) return null;
    final type = String.fromCharCodes(b.sublist(i + 4, i + 8));
    final end = i + 12 + len;
    if (_pngKeep.contains(type)) out.add(Uint8List.sublistView(b, i, end));
    i = end;
    if (type == 'IEND') return out.toBytes(); // trailing data dropped
  }
  return null;
}
