"""B3 item 7: photo_clean removes metadata with the standard library only.
B4 item 2: a JPEG keeps ONLY its EXIF Orientation (owner choice A)."""

import struct
import zlib

import pytest

from app.houses import photo_clean as pc
from tests.photodata import (
    GAMA,
    GIF,
    HEIC,
    IDAT,
    IEND,
    IHDR,
    JPEG,
    PNG,
    PNG_SIG,
    TEXT,
    exif_app1,
    exif_app1_le,
    exif_orientation_only,
    exif_tags,
    jpeg_with_metadata,
    png_chunk,
    png_with_metadata,
    segment,
    with_app,
)

LOCATION_BITS = [b"11.1474", b"76.0450", b"xmpmeta", b"secret comment", b"SEFT",
                 b"Photoshop", b"\x88\x25"]
ORIENTATION_6 = pc.orientation_app1(6)


def test_jpeg_metadata_is_gone_and_the_image_is_unchanged():
    dirty = jpeg_with_metadata()  # its EXIF holds GPS + Orientation 6
    assert all(bit in dirty for bit in LOCATION_BITS)  # the fixture really has them
    out = pc.clean(pc.JPEG, dirty)
    for bit in LOCATION_BITS:
        assert bit not in out, bit
    # same image segments as the plain photo, plus only the orientation block after SOI
    assert out == b"\xff\xd8" + ORIENTATION_6 + pc.clean(pc.JPEG, JPEG)[2:]
    assert out[-2:] == b"\xff\xd9"
    assert b"\xff\xe0" in out  # APP0 (JFIF) kept
    assert pc.clean(pc.JPEG, out) == out  # still parses, nothing more to remove
    sof = out.index(b"\xff\xc0")
    assert struct.unpack(">HH", out[sof + 5:sof + 9]) == (4, 6)  # 6x4 still


def test_png_metadata_chunks_are_gone_and_the_image_still_parses():
    dirty = png_with_metadata()
    for bit in (b"eXIf", b"tEXt", b"zTXt", b"iTXt", b"tIME", b"11.1474", b"trailer"):
        assert bit in dirty
    out = pc.clean(pc.PNG, dirty)
    assert out == PNG_SIG + IHDR + GAMA + IDAT + IEND
    for bit in (b"eXIf", b"tEXt", b"zTXt", b"iTXt", b"tIME", b"11.1474", b"trailer", b"MM\x00*"):
        assert bit not in out
    assert pc.clean(pc.PNG, out) == out
    assert zlib.decompress(out[out.index(b"IDAT") + 4:-12 - 4]) == b"\x00\xff\x00\x00\x00\x00\xff"


@pytest.mark.parametrize("ctype", [b"iCCP", b"sBIT", b"pHYs", b"bKGD", b"acTL", b"caNv"])
def test_other_png_chunks_are_dropped(ctype):
    out = pc.clean_png(PNG_SIG + IHDR + png_chunk(ctype, b"\x00" * 9) + IDAT + IEND)
    assert ctype not in out and out == PNG


@pytest.mark.parametrize("ctype", [b"PLTE", b"tRNS", b"gAMA", b"cHRM", b"sRGB"])
def test_allowed_png_chunks_are_kept(ctype):
    chunk = png_chunk(ctype, b"\x01\x02\x03")
    assert chunk in pc.clean_png(PNG_SIG + IHDR + chunk + IDAT + IEND)


def _bad_crc(chunk: bytes) -> bytes:
    return chunk[:-4] + bytes(4)


BAD = {
    "heic as jpeg": (pc.JPEG, HEIC), "heic as png": (pc.PNG, HEIC),
    "gif": (pc.JPEG, GIF), "text": (pc.JPEG, TEXT), "empty": (pc.JPEG, b""),
    "png sent as jpeg": (pc.JPEG, PNG), "jpeg sent as png": (pc.PNG, JPEG),
    "jpeg cut in half": (pc.JPEG, JPEG[: len(JPEG) // 2]),
    "jpeg without end": (pc.JPEG, JPEG[:-2]),
    "jpeg only start": (pc.JPEG, b"\xff\xd8\xff\xd9"),
    "jpeg bad length": (pc.JPEG, b"\xff\xd8\xff\xe0\xff\xff" + JPEG[6:]),
    "jpeg junk between segments": (pc.JPEG, JPEG[:20] + b"junk" + JPEG[20:]),
    "png cut": (pc.PNG, PNG[:-5]),
    "png bad crc": (pc.PNG, PNG_SIG + _bad_crc(IHDR) + IDAT + IEND),
    "png no idat": (pc.PNG, PNG_SIG + IHDR + IEND),
    "png starts without ihdr": (pc.PNG, PNG_SIG + IDAT + IHDR + IEND),
    "png zero width": (pc.PNG, PNG_SIG + png_chunk(b"IHDR", struct.pack(">IIBBBBB", 0, 1, 8, 2, 0, 0, 0))
                       + IDAT + IEND),
    "png bad chunk type": (pc.PNG, PNG_SIG + IHDR + png_chunk(b"a1b2", b"") + IDAT + IEND),
}


@pytest.mark.parametrize("name", BAD)
def test_anything_that_does_not_parse_is_refused(name):
    content_type, data = BAD[name]
    with pytest.raises(pc.UnsupportedPhoto):
        pc.clean(content_type, data)


def test_trailer_after_jpeg_end_is_dropped():
    assert pc.clean_jpeg(JPEG + b"MAKER TRAILER") == pc.clean_jpeg(JPEG)


# --- B4 item 2: orientation only (owner choice A) ------------------------------------

def _only_orientation(out: bytes, value: int) -> None:
    (exif,) = exif_tags(out)  # exactly one EXIF block
    assert list(exif["tags"]) == [0x0112], exif["tags"]  # no GPS, maker, time or other tags
    kind, n, raw = exif["tags"][0x0112]
    assert (kind, n) == (3, 1) and struct.unpack(exif["order"] + "H", raw[:2])[0] == value
    assert exif["next"] == 0  # no IFD1 (thumbnail) or any other IFD
    assert exif["size"] == 26  # header 8 + count 2 + one entry 12 + next 4: nothing hidden


def test_gps_and_orientation_6_keeps_orientation_6_only():
    dirty = with_app(exif_app1())  # big-endian: description with a location, Orientation 6, GPS IFD
    out = pc.clean_jpeg(dirty)
    _only_orientation(out, 6)
    for bit in (b"11.1474", b"76.0450", b"\x88\x25", b"\x01\x0e"):
        assert bit not in out, bit
    assert pc.clean_jpeg(out) == out  # cleaning again changes nothing


def test_little_endian_exif_keeps_orientation_only():
    out = pc.clean_jpeg(with_app(exif_app1_le(8)))
    _only_orientation(out, 8)
    for bit in (b"FakeMaker", b"2026:11:30", b"\x25\x88", b"\x0f\x01", b"\x32\x01"):
        assert bit not in out, bit


@pytest.mark.parametrize("value", range(2, 9))
@pytest.mark.parametrize("order", [">", "<"])
def test_every_rotation_value_survives_in_both_byte_orders(value, order):
    _only_orientation(pc.clean_jpeg(with_app(exif_orientation_only(value, order))), value)


def test_orientation_1_adds_no_exif():
    out = pc.clean_jpeg(with_app(exif_orientation_only(1)))
    assert exif_tags(out) == [] and out == pc.clean_jpeg(JPEG)


def test_no_orientation_tag_adds_no_exif():
    assert exif_tags(pc.clean_jpeg(JPEG)) == []  # the plain photo's EXIF has no Orientation


def _tiff_app1(tiff: bytes) -> bytes:
    return segment(0xE1, b"Exif\x00\x00" + tiff)


BROKEN_EXIF = {
    "header only": segment(0xE1, b"Exif\x00\x00"),
    "bad byte order": _tiff_app1(b"XX\x00\x2a" + struct.pack(">I", 8) + bytes(18)),
    "bad magic": _tiff_app1(b"MM\x00\x2b" + struct.pack(">I", 8) + bytes(18)),
    "ifd past the end": _tiff_app1(b"MM\x00\x2a" + struct.pack(">I", 4000)),
    "ifd inside header": _tiff_app1(b"MM\x00\x2a" + struct.pack(">I", 2) + bytes(18)),
    "count too big": _tiff_app1(b"MM\x00\x2a" + struct.pack(">IH", 8, 500) + bytes(12)),
    "orientation 9": exif_orientation_only(9),
    "orientation 0": exif_orientation_only(0),
    "orientation as LONG": _tiff_app1(b"MM\x00\x2a" + struct.pack(">IH", 8, 1)
                                      + struct.pack(">HHII", 0x0112, 4, 1, 6) + bytes(4)),
    "orientation with 2 values": _tiff_app1(b"MM\x00\x2a" + struct.pack(">IH", 8, 1)
                                            + struct.pack(">HHIHH", 0x0112, 3, 2, 6, 6) + bytes(4)),
    "entry cut short": _tiff_app1(b"MM\x00\x2a" + struct.pack(">IH", 8, 1) + struct.pack(">HH", 0x0112, 3)),
}


@pytest.mark.parametrize("name", BROKEN_EXIF)
def test_broken_exif_is_dropped_without_failing(name):
    out = pc.clean(pc.JPEG, with_app(BROKEN_EXIF[name]))  # no UnsupportedPhoto
    assert exif_tags(out) == [] and out == pc.clean_jpeg(JPEG)


def test_only_the_first_exif_block_counts():
    out = pc.clean_jpeg(b"\xff\xd8" + exif_orientation_only(3) + exif_orientation_only(6) + JPEG[2:])
    _only_orientation(out, 3)


def test_xmp_app1_is_not_read_as_exif():
    xmp = segment(0xE1, b"http://ns.adobe.com/xap/1.0/\x00<x:xmpmeta>Orientation 6</x:xmpmeta>")
    assert exif_tags(pc.clean_jpeg(with_app(xmp))) == []


def test_orientation_goes_after_a_leading_app0():
    app0 = segment(0xE0, b"JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00")
    out = pc.clean_jpeg(b"\xff\xd8" + app0 + exif_orientation_only(6) + JPEG[2:])
    assert out.startswith(b"\xff\xd8" + app0 + ORIENTATION_6)
    assert pc.clean_jpeg(out) == out


def test_read_orientation_never_raises_on_junk():
    for junk in (b"", b"Exif", b"Exif\x00\x00MM", b"Exif\x00\x00II*\x00\xff\xff\xff\xff", bytes(range(256))):
        assert pc.read_orientation(junk) is None


def test_png_is_unchanged_by_the_rotation_rule():
    assert pc.clean_png(png_with_metadata()) == PNG_SIG + IHDR + GAMA + IDAT + IEND
