import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/photos/image_metadata.dart';

/// r5 item 10: metadata (EXIF / GPS) is removed from photos before the app
/// keeps them. image_picker does not do this (it copies GPS tags).

/// A real 6x4 JPEG made with macOS sips (it already has a small EXIF block).
final _jpeg = base64Decode('/9j/4AAQSkZJRgABAQAASABIAAD/4QBMRXhpZgAATU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAA6ABAAMAAAABAAEAAKACAAQAAAABAAAABqADAAQAAAABAAAABAAAAAD/7QA4UGhvdG9zaG9wIDMuMAA4QklNBAQAAAAAAAA4QklNBCUAAAAAABDUHYzZjwCyBOmACZjs+EJ+/8AAEQgABAAGAwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//EALUQAAIBAwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX29/j5+v/EAB8BAAMBAQEBAQEBAQEAAAAAAAABAgMEBQYHCAkKC//EALURAAIBAgQEAwQHBQQEAAECdwABAgMRBAUhMQYSQVEHYXETIjKBCBRCkaGxwQkjM1LwFWJy0QoWJDThJfEXGBkaJicoKSo1Njc4OTpDREVGR0hJSlNUVVZXWFlaY2RlZmdoaWpzdHV2d3h5eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uLj5OXm5+jp6vLz9PX29/j5+v/bAEMAAgICAgICAwICAwUDAwMFBgUFBQUGCAYGBgYGCAoICAgICAgKCgoKCgoKCgwMDAwMDA4ODg4ODw8PDw8PDw8PD//bAEMBAgICBAQEBwQEBxALCQsQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEP/dAAQAAf/aAAwDAQACEQMRAD8A8Hooor+Yz/SA/9k=');

/// EXIF APP1 with Orientation = 6, an ImageDescription that holds a fake
/// location text, and a GPS IFD pointer + GPSLatitudeRef "N".
Uint8List _exifApp1() {
  const desc = 'LAT 11.1474 LON 76.0450';
  final d = utf8.encode('$desc\u0000');
  // TIFF big-endian. IFD0 at 8: 3 entries (2 + 3*12 + 4 = 42) -> data at 50.
  final descOffset = 50;
  final gpsIfd = descOffset + d.length;
  final tiff = BytesBuilder()
    ..add([0x4D, 0x4D, 0x00, 0x2A, 0, 0, 0, 8])
    ..add([0, 3])
    ..add([0x01, 0x0E, 0, 2, 0, 0, 0, d.length, 0, 0, 0, descOffset]) // ImageDescription
    ..add([0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0]) // Orientation = 6
    ..add([0x88, 0x25, 0, 4, 0, 0, 0, 1, 0, 0, 0, gpsIfd]) // GPSInfo pointer
    ..add([0, 0, 0, 0])
    ..add(d)
    ..add([0, 1, 0x00, 0x01, 0, 2, 0, 0, 0, 2, 0x4E, 0, 0, 0, 0, 0, 0, 0]); // GPSLatitudeRef "N"
  final payload = [...utf8.encode('Exif'), 0, 0, ...tiff.toBytes()];
  final len = payload.length + 2;
  return Uint8List.fromList([0xFF, 0xE1, len >> 8, len & 0xFF, ...payload]);
}

/// Real JPEG + our GPS EXIF + XMP + a comment + a trailer after the end.
Uint8List _withMetadata() {
  final xmp = utf8.encode('http://ns.adobe.com/xap/1.0/\u0000<x:xmpmeta>GPS 11.1474</x:xmpmeta>');
  final com = utf8.encode('secret comment');
  return Uint8List.fromList([
    0xFF, 0xD8,
    ..._exifApp1(),
    0xFF, 0xE1, (xmp.length + 2) >> 8, (xmp.length + 2) & 0xFF, ...xmp,
    0xFF, 0xFE, (com.length + 2) >> 8, (com.length + 2) & 0xFF, ...com,
    ..._jpeg.sublist(2),
    ...utf8.encode('SEFT trailer 11.1474'),
  ]);
}

bool _contains(List<int> hay, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= hay.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (hay[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

void main() {
  test('JPEG: GPS EXIF, XMP, comment and trailer removed', () {
    final input = _withMetadata();
    expect(_contains(input, utf8.encode('11.1474')), isTrue, reason: 'fixture has the location text');
    final out = stripImageMetadata(input)!;
    expect(_contains(out, utf8.encode('11.1474')), isFalse);
    expect(_contains(out, [0x88, 0x25]), isFalse, reason: 'no GPS IFD pointer');
    expect(_contains(out, utf8.encode('xmpmeta')), isFalse);
    expect(_contains(out, utf8.encode('secret comment')), isFalse);
    expect(_contains(out, utf8.encode('SEFT')), isFalse);
    expect(out.sublist(0, 2), [0xFF, 0xD8]);
    expect(out.sublist(out.length - 2), [0xFF, 0xD9]);
  });

  test('JPEG: orientation kept as a minimal EXIF with nothing else', () {
    final out = stripImageMetadata(_withMetadata())!;
    expect(jpegOrientation(out), 6);
    // The only APP1 is our 34-byte orientation block.
    expect(out.sublist(2, 6), [0xFF, 0xE1, 0x00, 0x22]);
  });

  test('JPEG with no orientation gets no EXIF at all', () {
    final out = stripImageMetadata(_jpeg)!;
    expect(_contains(out, utf8.encode('Exif')), isFalse);
  });

  testWidgets('a stripped JPEG still decodes at the same size', (tester) async {
    final out = stripImageMetadata(_withMetadata())!;
    final size = await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(out);
      final frame = await codec.getNextFrame();
      return (frame.image.width, frame.image.height);
    });
    // Orientation 6 = rotated 90 degrees, so 6x4 may be shown as 4x6.
    expect({size, (6, 4), (4, 6)}.length, 2, reason: 'decoded: $size');
  });

  test('PNG: eXIf, tEXt and trailing data removed; image chunks kept', () {
    List<int> chunk(String type, List<int> data) {
      final t = utf8.encode(type);
      final l = data.length;
      return [l >> 24, (l >> 16) & 0xFF, (l >> 8) & 0xFF, l & 0xFF, ...t, ...data, 0, 0, 0, 0];
    }
    final png = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      ...chunk('IHDR', List.filled(13, 1)),
      ...chunk('eXIf', utf8.encode('GPS 11.1474')),
      ...chunk('tEXt', utf8.encode('Location\u000011.1474')),
      ...chunk('IDAT', [1, 2, 3]),
      ...chunk('IEND', []),
      ...utf8.encode('trailer 11.1474'),
    ]);
    final out = stripImageMetadata(png)!;
    expect(_contains(out, utf8.encode('11.1474')), isFalse);
    expect(_contains(out, utf8.encode('IHDR')), isTrue);
    expect(_contains(out, utf8.encode('IDAT')), isTrue);
    expect(_contains(out, utf8.encode('IEND')), isTrue);
  });

  test('other formats and broken files are refused (null)', () {
    expect(stripImageMetadata(Uint8List.fromList(utf8.encode('....ftypheic'))), isNull);
    expect(stripImageMetadata(Uint8List.fromList(utf8.encode('RIFF....WEBP'))), isNull);
    expect(stripImageMetadata(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0xFF])), isNull);
  });
}
