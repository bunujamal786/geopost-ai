"""B3 item 7: gate and house photos (raw body, 5 MB cap, metadata removed)."""

import asyncio
import re

import pytest

from app.api import houses as houses_api
from app.config import get_settings
from app.houses import photo_clean, photo_store
from tests.authdata import phone
from tests.housedata import make_world
from tests.photodata import (
    GIF,
    HEIC,
    JPEG,
    PNG,
    TEXT,
    exif_tags,
    jpeg_with_metadata,
    png_with_metadata,
)

UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
CAP = houses_api.MAX_PHOTO_BYTES


@pytest.fixture
def w(api):
    return make_world(api)


def upload(api, token, house_id, data, content_type="image/jpeg", kind="gate"):
    return api.request("PUT", f"/houses/{house_id}/photos/{kind}", token, content=data,
                       headers={"Content-Type": content_type})


def download(api, token, house_id, kind="gate"):
    return api.request("GET", f"/houses/{house_id}/photos/{kind}", token)


def files() -> list[str]:
    folder = get_settings().photo_dir
    return sorted(p.name for p in folder.iterdir()) if folder.exists() else []


def rows(api, house_id):
    return api.sql("SELECT kind::text, file_name, content_type, bytes FROM house_photos WHERE house_id = :h "
                   "ORDER BY kind", h=house_id).all()


def test_photos_go_to_the_temporary_folder(api):
    assert "storage" not in str(get_settings().photo_dir)


def test_jpeg_upload_removes_gps_exif_and_reads_back_clean(api, w):
    r = upload(api, w.token_b, w.house_b, jpeg_with_metadata())
    assert r.status_code == 200, r.text
    # the fixture's EXIF holds Orientation 6: only that survives (B4 item 2, owner choice A)
    clean = b"\xff\xd8" + photo_clean.orientation_app1(6) + photo_clean.clean_jpeg(JPEG)[2:]
    assert r.json() == {"kind": "gate", "content_type": "image/jpeg", "bytes": len(clean)}
    got = download(api, w.token_b, w.house_b)
    assert got.status_code == 200 and got.content == clean
    for bit in (b"11.1474", b"\x88\x25", b"xmpmeta", b"SEFT"):
        assert bit not in got.content
    (exif,) = exif_tags(got.content)
    assert list(exif["tags"]) == [0x0112]
    assert got.headers["content-type"] == "image/jpeg"
    assert got.headers["cache-control"] == "private, no-store"
    (name,) = files()
    assert (get_settings().photo_dir / name).read_bytes() == clean  # the file on disk is clean too


def test_png_upload_removes_exif_and_text_chunks(api, w):
    r = upload(api, w.token_b, w.house_b, png_with_metadata(), "image/png", kind="house")
    assert r.status_code == 200, r.text
    got = download(api, w.token_b, w.house_b, "house")
    assert got.headers["content-type"] == "image/png"
    for bit in (b"eXIf", b"tEXt", b"zTXt", b"iTXt", b"tIME", b"11.1474"):
        assert bit not in got.content
    assert photo_clean.clean_png(got.content) == got.content


def test_house_view_shows_which_photos_exist(api, w):
    upload(api, w.token_b, w.house_b, JPEG)
    assert api.get(f"/houses/{w.house_b}", token=w.token_b).json()["photos"] == {"gate": True, "house": False}
    assert api.get(f"/houses/{w.house_b}", token=w.token_entr).json()["photos"] == {"gate": True, "house": False}


@pytest.mark.parametrize(
    "data,content_type",
    [
        (HEIC, "image/jpeg"), (HEIC, "image/heic"), (GIF, "image/gif"), (GIF, "image/jpeg"),
        (TEXT, "image/jpeg"), (JPEG[: len(JPEG) // 2], "image/jpeg"), (b"", "image/jpeg"),
        (PNG, "image/jpeg"), (JPEG, "image/png"), (JPEG, "application/octet-stream"), (JPEG, ""),
    ],
)
def test_unsupported_photos_get_415_and_nothing_is_stored(api, w, data, content_type):
    r = upload(api, w.token_b, w.house_b, data, content_type)
    assert r.status_code == 415 and r.json() == {"error": "unsupported_photo"}
    assert files() == [] and rows(api, w.house_b) == []


def test_content_type_with_parameters_is_fine(api, w):
    assert upload(api, w.token_b, w.house_b, JPEG, "Image/JPEG; charset=binary").status_code == 200


def test_declared_size_over_5_mb_is_refused_before_reading(api, w):
    r = upload(api, w.token_b, w.house_b, b"\xff" * (CAP + 1))
    assert r.status_code == 413 and r.json() == {"error": "photo_too_large"}
    assert files() == [] and rows(api, w.house_b) == []


def test_streamed_body_stops_at_the_cap(api, w):
    """Talks ASGI directly: the TestClient reads a streamed body completely before
    the app sees it, so it cannot show where the server stopped reading."""
    chunk, total = 64 * 1024, 160  # 10 MB offered in 64 KB pieces, no Content-Length
    state = {"given": 0, "messages": []}

    async def receive():
        if state["given"] < total:
            state["given"] += 1
            return {"type": "http.request", "body": b"\xff" * chunk, "more_body": True}
        if state["given"] == total:
            state["given"] += 1
            return {"type": "http.request", "body": b"", "more_body": False}
        return {"type": "http.disconnect"}

    async def send(message):
        state["messages"].append(message)

    path = f"/api/v1/houses/{w.house_b}/photos/gate"
    scope = {
        "type": "http", "asgi": {"version": "3.0"}, "http_version": "1.1", "method": "PUT",
        "scheme": "http", "path": path, "raw_path": path.encode(), "query_string": b"", "root_path": "",
        "headers": [(b"host", b"testserver"), (b"authorization", f"Bearer {w.token_b}".encode()),
                    (b"content-type", b"image/jpeg")],
        "client": ("127.0.0.1", 50000), "server": ("testserver", 80),
    }
    asyncio.run(api.client.app(scope, receive, send))
    start = next(m for m in state["messages"] if m["type"] == "http.response.start")
    body = b"".join(m.get("body", b"") for m in state["messages"] if m["type"] == "http.response.body")
    assert start["status"] == 413 and body == b'{"error":"photo_too_large"}'
    assert state["given"] == CAP // chunk + 1  # 5 MB + one piece read; the other ~5 MB never
    assert files() == []


def test_read_capped_allows_exactly_the_cap():
    async def chunks(sizes):
        for n in sizes:
            yield b"x" * n

    assert len(asyncio.run(photo_store.read_capped(chunks([CAP // 2, CAP // 2]), CAP))) == CAP
    with pytest.raises(photo_store.TooLarge):
        asyncio.run(photo_store.read_capped(chunks([CAP, 1]), CAP))


def test_exactly_5_mb_is_read_then_judged_by_content(api, w):
    r = upload(api, w.token_b, w.house_b, b"\xff\xd8\xff" + b"\x00" * (CAP - 3))
    assert r.status_code == 415  # not 413: 5 MB is allowed, but this is not a JPEG


def test_replace_leaves_exactly_one_file(api, w):
    upload(api, w.token_b, w.house_b, JPEG)
    (first,) = files()
    r = upload(api, w.token_b, w.house_b, png_with_metadata(), "image/png")
    assert r.status_code == 200
    (second,) = files()
    assert second != first
    assert rows(api, w.house_b) == [("gate", second, "image/png", r.json()["bytes"])]
    assert download(api, w.token_b, w.house_b).headers["content-type"] == "image/png"


def test_gate_and_house_are_separate(api, w):
    upload(api, w.token_b, w.house_b, JPEG, kind="gate")
    upload(api, w.token_b, w.house_b, PNG, "image/png", kind="house")
    assert len(files()) == 2 and [r[0] for r in rows(api, w.house_b)] == ["gate", "house"]


def test_file_names_hold_no_house_id_name_or_phone(api, w):
    upload(api, w.token_b, w.house_b, JPEG)
    upload(api, w.token_b, w.house_b, JPEG, kind="house")
    code = api.scalar("SELECT house_code FROM houses WHERE id = :h", h=w.house_b)
    for name in files():
        assert UUID_RE.fullmatch(name)  # no temp files left either
        assert code not in name and "House" not in name and phone(2)[-4:] not in name


def test_failure_after_the_file_is_written_leaves_no_file_and_no_row(api, w, monkeypatch):
    def broken(*args, **kwargs):
        raise RuntimeError("log failed")

    monkeypatch.setattr(houses_api.audit, "log", broken)
    with pytest.raises(RuntimeError):
        upload(api, w.token_b, w.house_b, JPEG)
    assert files() == [] and rows(api, w.house_b) == []


def test_failed_replace_keeps_the_old_photo(api, w, monkeypatch):
    upload(api, w.token_b, w.house_b, JPEG)
    (old,) = files()
    monkeypatch.setattr(houses_api.audit, "log", lambda *a, **k: (_ for _ in ()).throw(RuntimeError()))
    with pytest.raises(RuntimeError):
        upload(api, w.token_b, w.house_b, PNG, "image/png")
    assert files() == [old] and rows(api, w.house_b)[0][1] == old


def test_logs_hold_the_kind_only(api, w):
    upload(api, w.token_b, w.house_b, JPEG, kind="house")
    api.request("DELETE", f"/houses/{w.house_b}/photos/house", w.token_b)
    got = api.sql("SELECT action, details FROM access_log WHERE house_id = :h ORDER BY id", h=w.house_b).all()
    assert got == [("photo_added", {"kind": "house"}), ("photo_removed", {"kind": "house"})]


# --- who may read and delete -----------------------------------------------------

def test_id_and_entrance_member_can_read_but_not_change(api, w):
    upload(api, w.token_b, w.house_b, JPEG)
    assert download(api, w.token_entr, w.house_b).status_code == 200
    for r in (upload(api, w.token_entr, w.house_b, PNG, "image/png"),
              api.request("DELETE", f"/houses/{w.house_b}/photos/gate", w.token_entr)):
        assert r.status_code == 403 and r.json() == {"error": "owner_only"}
    assert len(files()) == 1


def test_id_only_member_gets_404_for_photos(api, w):
    upload(api, w.token_b, w.house_b, JPEG)
    r = download(api, w.token_only, w.house_b)
    assert r.status_code == 404 and r.json() == {"error": "not_found"}


def test_stranger_gets_404_and_uploads_nothing(api, w):
    upload(api, w.token_b, w.house_b, JPEG)
    assert download(api, w.token_a, w.house_b).status_code == 404
    assert upload(api, w.token_a, w.house_b, PNG, "image/png").status_code == 404
    assert len(files()) == 1


def test_missing_photo_and_unknown_kind_are_404(api, w):
    assert download(api, w.token_b, w.house_b).json() == {"error": "not_found"}
    for method in ("GET", "PUT", "DELETE"):
        r = api.request(method, f"/houses/{w.house_b}/photos/selfie", w.token_b, content=JPEG,
                        headers={"Content-Type": "image/jpeg"})
        assert r.status_code == 404, method


def test_delete_removes_row_and_file(api, w):
    upload(api, w.token_b, w.house_b, JPEG)
    r = api.request("DELETE", f"/houses/{w.house_b}/photos/gate", w.token_b)
    assert r.status_code == 204
    assert files() == [] and rows(api, w.house_b) == []
    r = api.request("DELETE", f"/houses/{w.house_b}/photos/gate", w.token_b)
    assert r.status_code == 404


def test_row_without_file_answers_404(api, w):
    upload(api, w.token_b, w.house_b, JPEG)
    (name,) = files()
    (get_settings().photo_dir / name).unlink()
    assert download(api, w.token_b, w.house_b).status_code == 404
