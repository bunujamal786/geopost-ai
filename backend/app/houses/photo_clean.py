"""Remove metadata from resident photos, with the standard library only.

The app already strips metadata; the server does it again so nothing like a
GPS tag is ever stored, whatever a client sends.

- JPEG: keep the image segments, drop APP1-APP15 (EXIF, GPS, XMP, ICC, maker
  data, Adobe, ...) and COM (comments), and drop anything after EOI
  (trailers). APP0 (JFIF) is kept. Owner choice A (2026-11-30): the EXIF
  Orientation value (tag 0x0112) is read first; if it is 2-8, ONE new minimal
  APP1 "Exif" segment holding only that tag is written back (after APP0), so a
  sideways photo still shows the right way up. Value 1, missing or unreadable:
  nothing is written. No location or personal data can survive this.
- PNG: keep only IHDR, PLTE, IDAT, IEND, tRNS, gAMA, cHRM, sRGB; drop every
  other chunk (eXIf, tEXt, zTXt, iTXt, tIME, iCCP, ...) and anything after
  IEND. Every chunk's CRC is checked.

Anything that does not parse cleanly raises UnsupportedPhoto (415).
"""

import zlib

JPEG, PNG = "image/jpeg", "image/png"
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
PNG_KEEP = {b"IHDR", b"PLTE", b"IDAT", b"IEND", b"tRNS", b"gAMA", b"cHRM", b"sRGB"}
# Start-of-frame markers (C4 = DHT, C8 = JPG extension, CC = DAC are not frames).
_SOF = set(range(0xC0, 0xD0)) - {0xC4, 0xC8, 0xCC}
_EOI, _SOS, _COM = 0xD9, 0xDA, 0xFE


class UnsupportedPhoto(ValueError):
    """Not a JPEG or PNG that parses cleanly. The message holds no image data."""


def sniff(data: bytes) -> str | None:
    if data[:3] == b"\xff\xd8\xff":
        return JPEG
    if data[:8] == PNG_SIGNATURE:
        return PNG
    return None


def clean(content_type: str, data: bytes) -> bytes:
    """Cleaned bytes; the magic bytes must match the declared content type."""
    if sniff(data) != content_type:
        raise UnsupportedPhoto("type")
    return clean_jpeg(data) if content_type == JPEG else clean_png(data)


_APP0, _APP1 = 0xE0, 0xE1
_ORIENTATION = 0x0112
_EXIF_HEADER = b"Exif\x00\x00"


def read_orientation(app1_payload: bytes) -> int | None:
    """The EXIF Orientation (1-8) from an APP1 payload, or None if absent or unreadable.

    Reads only IFD0 (where the tag lives), both byte orders; never raises.
    """
    if not app1_payload.startswith(_EXIF_HEADER):
        return None
    tiff = app1_payload[len(_EXIF_HEADER):]
    if len(tiff) < 8 or tiff[:4] not in (b"II*\x00", b"MM\x00*"):
        return None
    order = "little" if tiff[:2] == b"II" else "big"

    def num(at: int, size: int) -> int | None:
        return int.from_bytes(tiff[at:at + size], order) if 0 <= at and at + size <= len(tiff) else None

    ifd = num(4, 4)
    count = num(ifd, 2) if ifd is not None and ifd >= 8 else None
    if count is None:
        return None
    for k in range(count):
        at = ifd + 2 + 12 * k
        tag, kind, n = num(at, 2), num(at + 2, 2), num(at + 4, 4)
        if tag is None or kind is None or n is None:
            return None
        if tag == _ORIENTATION:
            value = num(at + 8, 2) if kind == 3 and n == 1 else None  # SHORT, one value
            return value if value is not None and 1 <= value <= 8 else None
    return None


def orientation_app1(value: int) -> bytes:
    """A whole APP1 segment: big-endian TIFF, IFD0 with the Orientation entry only."""
    tiff = (b"MM\x00*" + (8).to_bytes(4, "big") + (1).to_bytes(2, "big")
            + _ORIENTATION.to_bytes(2, "big") + (3).to_bytes(2, "big") + (1).to_bytes(4, "big")
            + value.to_bytes(2, "big") + bytes(2) + bytes(4))  # value, padding, no next IFD
    payload = _EXIF_HEADER + tiff
    return bytes((0xFF, _APP1)) + (len(payload) + 2).to_bytes(2, "big") + payload


def _drop_jpeg_segment(marker: int) -> bool:
    return 0xE1 <= marker <= 0xEF or marker == _COM


def clean_jpeg(data: bytes) -> bytes:
    n = len(data)
    if n < 4 or data[:2] != b"\xff\xd8":
        raise UnsupportedPhoto("jpeg start")
    out = bytearray(b"\xff\xd8")
    i, seen_frame, seen_scan = 2, False, False
    orientation: int | None = None
    seen_exif = False
    insert_at = 2  # after SOI, or after a leading APP0 (JFIF wants APP0 first)
    first_segment = True
    while True:
        if i >= n or data[i] != 0xFF:
            raise UnsupportedPhoto("jpeg marker")
        while i < n and data[i] == 0xFF:  # fill bytes
            i += 1
        if i >= n:
            raise UnsupportedPhoto("jpeg truncated")
        marker = data[i]
        i += 1
        if marker == _EOI:
            if not (seen_frame and seen_scan):
                raise UnsupportedPhoto("jpeg without image")
            out += b"\xff\xd9"
            if orientation is not None and orientation != 1:
                out[insert_at:insert_at] = orientation_app1(orientation)
            return bytes(out)  # anything after EOI (trailers) is dropped
        if marker in (0x00, 0x01, 0xD8) or 0xD0 <= marker <= 0xD7:
            raise UnsupportedPhoto("jpeg stray marker")
        if i + 2 > n:
            raise UnsupportedPhoto("jpeg truncated")
        length = int.from_bytes(data[i:i + 2], "big")
        if length < 2 or i + length > n:
            raise UnsupportedPhoto("jpeg segment length")
        payload = data[i + 2:i + length]
        i += length
        if marker in _SOF:
            # precision, height, width, components
            if len(payload) < 6 or int.from_bytes(payload[3:5], "big") == 0 or not 1 <= payload[5] <= 4:
                raise UnsupportedPhoto("jpeg frame")
            seen_frame = True
        if marker == _APP1 and not seen_exif and payload.startswith(_EXIF_HEADER):
            seen_exif = True  # only the first EXIF block counts
            orientation = read_orientation(payload)
        if not _drop_jpeg_segment(marker):
            out += bytes((0xFF, marker)) + data[i - length:i]
            if first_segment and marker == _APP0:
                insert_at = len(out)
        first_segment = False
        if marker == _SOS:
            if not seen_frame:
                raise UnsupportedPhoto("jpeg scan before frame")
            seen_scan = True
            i = _copy_scan(data, i, out)


def _copy_scan(data: bytes, i: int, out: bytearray) -> int:
    """Copy entropy-coded data up to the next real marker; return its position."""
    start, n = i, len(data)
    while True:
        j = data.find(b"\xff", i)
        if j < 0 or j + 1 >= n:
            raise UnsupportedPhoto("jpeg truncated scan")
        nxt = data[j + 1]
        if nxt == 0x00 or 0xD0 <= nxt <= 0xD7:  # stuffed byte or restart marker
            i = j + 2
        elif nxt == 0xFF:  # fill byte before a marker
            i = j + 1
        else:
            out += data[start:j]
            return j


def clean_png(data: bytes) -> bytes:
    n = len(data)
    if data[:8] != PNG_SIGNATURE:
        raise UnsupportedPhoto("png start")
    out = bytearray(PNG_SIGNATURE)
    i, first, seen_data = 8, True, False
    while True:
        if i + 12 > n:
            raise UnsupportedPhoto("png truncated")
        length = int.from_bytes(data[i:i + 4], "big")
        ctype = data[i + 4:i + 8]
        end = i + 12 + length
        if length > 0x7FFFFFFF or not ctype.isalpha() or end > n:
            raise UnsupportedPhoto("png chunk")
        body = data[i + 8:i + 8 + length]
        if zlib.crc32(ctype + body) != int.from_bytes(data[end - 4:end], "big"):
            raise UnsupportedPhoto("png crc")
        if first:
            if ctype != b"IHDR" or length != 13 or body[:4] == b"\0\0\0\0" or body[4:8] == b"\0\0\0\0":
                raise UnsupportedPhoto("png header")
            first = False
        elif ctype == b"IHDR":
            raise UnsupportedPhoto("png header twice")
        if ctype == b"IDAT":
            seen_data = True
        if ctype in PNG_KEEP:
            out += data[i:end]
        i = end
        if ctype == b"IEND":
            if not seen_data:
                raise UnsupportedPhoto("png without image")
            return bytes(out)  # anything after IEND is dropped
