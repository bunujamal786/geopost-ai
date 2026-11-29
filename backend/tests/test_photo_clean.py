"""B3 item 7: photo_clean removes metadata with the standard library only."""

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
    jpeg_with_metadata,
    png_chunk,
    png_with_metadata,
)

LOCATION_BITS = [b"11.1474", b"76.0450", b"Exif", b"xmpmeta", b"secret comment", b"SEFT",
                 b"Photoshop", b"\x88\x25"]


def test_jpeg_metadata_is_gone_and_the_image_is_unchanged():
    dirty = jpeg_with_metadata()
    assert all(bit in dirty for bit in LOCATION_BITS)  # the fixture really has them
    out = pc.clean(pc.JPEG, dirty)
    for bit in LOCATION_BITS:
        assert bit not in out, bit
    assert out == pc.clean(pc.JPEG, JPEG)  # same image segments as the plain photo
    assert out[:4] == b"\xff\xd8\xff\xe0" and out[-2:] == b"\xff\xd9"  # APP0 (JFIF) kept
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
