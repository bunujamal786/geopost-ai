"""Fake photos for the B3 tests, built by hand (no image library).

JPEG: a real 6x4 JPEG made with macOS sips (the same one the app's tests use).
The location values written into the metadata are fake.
"""

import base64
import struct
import zlib

JPEG = base64.b64decode(
    "/9j/4AAQSkZJRgABAQAASABIAAD/4QBMRXhpZgAATU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAA6ABAAMAAAABAAEAAKAC"
    "AAQAAAABAAAABqADAAQAAAABAAAABAAAAAD/7QA4UGhvdG9zaG9wIDMuMAA4QklNBAQAAAAAAAA4QklNBCUAAAAAABDUHYzZ"
    "jwCyBOmACZjs+EJ+/8AAEQgABAAGAwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//EALUQAAIB"
    "AwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5OkNE"
    "RUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfI"
    "ycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX29/j5+v/EAB8BAAMBAQEBAQEBAQEAAAAAAAABAgMEBQYHCAkKC//EALURAAIB"
    "AgQEAwQHBQQEAAECdwABAgMRBAUhMQYSQVEHYXETIjKBCBRCkaGxwQkjM1LwFWJy0QoWJDThJfEXGBkaJicoKSo1Njc4OTpD"
    "REVGR0hJSlNUVVZXWFlaY2RlZmdoaWpzdHV2d3h5eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXG"
    "x8jJytLT1NXW19jZ2uLj5OXm5+jp6vLz9PX29/j5+v/bAEMAAgICAgICAwICAwUDAwMFBgUFBQUGCAYGBgYGCAoICAgICAgK"
    "CgoKCgoKCgwMDAwMDA4ODg4ODw8PDw8PDw8PD//bAEMBAgICBAQEBwQEBxALCQsQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ"
    "EBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEP/dAAQAAf/aAAwDAQACEQMRAD8A8Hooor+Yz/SA/9k="
)

FAKE_LOCATION = b"LAT 11.1474 LON 76.0450"


def exif_app1() -> bytes:
    """EXIF APP1 with an ImageDescription holding a location text, Orientation = 6
    and a GPS IFD pointer + GPSLatitudeRef "N" (big-endian TIFF)."""
    desc = FAKE_LOCATION + b"\0"
    desc_offset = 50  # IFD0 at 8: 3 entries -> 2 + 36 + 4 = 42 -> data at 50
    gps_ifd = desc_offset + len(desc)
    tiff = (
        b"MM\x00\x2a\x00\x00\x00\x08" + struct.pack(">H", 3)
        + struct.pack(">HHII", 0x010E, 2, len(desc), desc_offset)
        + struct.pack(">HHIHH", 0x0112, 3, 1, 6, 0)
        + struct.pack(">HHII", 0x8825, 4, 1, gps_ifd)
        + b"\x00\x00\x00\x00" + desc
        + struct.pack(">H", 1) + struct.pack(">HHI", 0x0001, 2, 2) + b"N\x00\x00\x00" + b"\x00\x00\x00\x00"
    )
    payload = b"Exif\x00\x00" + tiff
    return b"\xff\xe1" + struct.pack(">H", len(payload) + 2) + payload


def segment(marker: int, payload: bytes) -> bytes:
    return bytes((0xFF, marker)) + struct.pack(">H", len(payload) + 2) + payload


def jpeg_with_metadata() -> bytes:
    """Real JPEG + GPS EXIF + XMP + a comment + an APP13 + a trailer after EOI."""
    xmp = b"http://ns.adobe.com/xap/1.0/\x00<x:xmpmeta>GPS 11.1474</x:xmpmeta>"
    return (
        b"\xff\xd8" + exif_app1() + segment(0xE1, xmp) + segment(0xFE, b"secret comment 11.1474")
        + segment(0xED, b"Photoshop 3.0\x00 11.1474") + JPEG[2:] + b"SEFT trailer 11.1474"
    )


def png_chunk(ctype: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", zlib.crc32(ctype + data))


PNG_SIG = b"\x89PNG\r\n\x1a\n"
IHDR = png_chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 1, 8, 2, 0, 0, 0))  # 2x1 RGB
IDAT = png_chunk(b"IDAT", zlib.compress(b"\x00\xff\x00\x00\x00\x00\xff"))
GAMA = png_chunk(b"gAMA", struct.pack(">I", 45455))
IEND = png_chunk(b"IEND", b"")
PNG = PNG_SIG + IHDR + IDAT + IEND


def png_with_metadata() -> bytes:
    """PNG + eXIf (GPS), tEXt, zTXt, iTXt, tIME (all dropped) + gAMA (kept) + a trailer."""
    exif = exif_app1()[10:]  # the TIFF part of the APP1 above
    return (
        PNG_SIG + IHDR + png_chunk(b"eXIf", exif)
        + png_chunk(b"tEXt", b"Comment\x00" + FAKE_LOCATION)
        + png_chunk(b"zTXt", b"Location\x00\x00" + zlib.compress(FAKE_LOCATION))
        + png_chunk(b"iTXt", b"GPS\x00\x00\x00\x00\x00" + FAKE_LOCATION)
        + png_chunk(b"tIME", struct.pack(">HBBBBB", 2026, 11, 29, 10, 0, 0))
        + GAMA + IDAT + IEND + b"trailer 11.1474"
    )


HEIC = b"\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1heic" + b"\x00" * 64
GIF = b"GIF89a\x01\x00\x01\x00\x80\x00\x00\xff\xff\xff\x00\x00\x00!\xf9\x04\x01\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00;"
TEXT = b"This is not a photo. LAT 11.1474\n"
