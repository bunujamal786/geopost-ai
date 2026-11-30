"""B4 item 6: the delivery house view and the house photos for an open parcel."""


import logging

import pytest

from app.houses import photo_clean
from tests.authdata import phone
from tests.deliverydata import OWNER_A, make_dworld
from tests.housedata import POINT_A
from tests.photodata import JPEG, PNG, jpeg_with_metadata

ENDED = {"error": "access_ended"}


@pytest.fixture
def d(api):
    w = make_dworld(api)
    w.log_start = api.scalar("SELECT coalesce(max(id), 0) FROM access_log")
    return w


def logs(api, d, action):
    return api.sql("SELECT actor_user_id, actor_role::text, house_id, parcel_id, details FROM access_log "
                   "WHERE id > :s AND action = :a ORDER BY id", s=d.log_start, a=action).all()


def view(api, d, parcel=None, token=None):
    return api.get(f"/delivery/parcels/{parcel or d.mine}", token or d.token)


def owner_upload(api, d, kind="gate", data=None, content_type="image/jpeg"):
    r = api.request("PUT", f"/houses/{d.house_a}/photos/{kind}", d.token_owner_a,
                    content=data or jpeg_with_metadata(), headers={"Content-Type": content_type})
    assert r.status_code == 200, r.text


def photo(api, d, kind="gate", parcel=None):
    return api.get(f"/delivery/parcels/{parcel or d.mine}/photos/{kind}", d.token)


KEYS = {"parcel_id", "status", "recipient_name", "house_code", "house_name", "address", "entrance",
        "entrance_note", "landmarks", "photos", "navigation_allowed", "calls_allowed", "resident_first_name"}


def test_open_parcel_shows_the_delivery_house(api, d):
    r = view(api, d)
    assert r.status_code == 200, r.text
    b = r.json()
    assert set(b) == KEYS
    assert b["parcel_id"] == str(d.mine) and b["status"] == "assigned" and b["recipient_name"] == "Asha Menon"
    assert b["house_code"] == "GP-AAA-AAA-AAA" and b["house_name"] == "House A"
    assert b["address"] == {"road": "Demo Road", "area": "Demo Area", "pin": "676121"}
    assert b["entrance"] == {"lat": POINT_A[0], "lon": POINT_A[1]}  # 5 decimals
    assert b["entrance_note"] == "Ring the bell." and b["landmarks"] == ["Blue gate"]
    assert b["photos"] == {"gate": False, "house": False}
    assert b["navigation_allowed"] is True and b["calls_allowed"] is True
    assert b["resident_first_name"] == "Owner"  # "Owner A": first name only
    assert phone(OWNER_A) not in r.text and phone(OWNER_A)[-4:] not in r.text


def test_entrance_is_rounded_to_5_decimals(api, d):
    api.sql("UPDATE houses SET entrance_point = ST_GeogFromText('SRID=4326;POINT(0.0123456789 -0.0234567891)') "
            "WHERE id = :h", h=d.house_a)
    assert view(api, d).json()["entrance"] == {"lat": -0.02346, "lon": 0.01235}


def test_each_view_writes_one_log_row_without_points(api, d):
    view(api, d)
    view(api, d)
    rows = logs(api, d, "entrance_viewed")
    assert len(rows) == 2
    for actor, role, house, parcel, details in rows:
        assert (actor, role, house, parcel, details) == (d.partner, "delivery_partner", d.house_a, d.mine, {})


def test_house_without_consent_still_shows_the_entrance(api, d):
    api.sql("UPDATE houses SET delivery_consent = false, calls_allowed = false WHERE id = :h", h=d.house_a)
    b = view(api, d).json()
    assert b["navigation_allowed"] is False and b["calls_allowed"] is False
    assert b["entrance"] == {"lat": POINT_A[0], "lon": POINT_A[1]}


def test_gps_readings_are_never_returned(api, d, caplog):
    caplog.set_level(logging.DEBUG)
    api.sql("UPDATE houses SET inside_point = ST_GeogFromText('SRID=4326;POINT(0.06789 -0.05432)'), "
            "inside_accuracy_m = 7, inside_captured_at = now(), "
            "entrance_gps_point = ST_GeogFromText('SRID=4326;POINT(0.07654 -0.04321)'), "
            "entrance_gps_accuracy_m = 9, entrance_gps_captured_at = now() WHERE id = :h", h=d.house_a)
    r = view(api, d)
    for bit in ("06789", "05432", "07654", "04321", "reading", "accuracy"):
        assert bit not in r.text
    for value in POINT_A:
        assert str(value) not in caplog.text


def test_missing_owner_name_gives_no_first_name(api, d):
    api.sql("UPDATE users SET display_name = NULL WHERE id = :u", u=d.owner_a)
    assert view(api, d).json()["resident_first_name"] is None


def test_photo_flags_follow_the_owners_photos(api, d):
    owner_upload(api, d, "house", PNG, "image/png")
    assert view(api, d).json()["photos"] == {"gate": False, "house": True}


# --- ended and not mine ---------------------------------------------------------

def test_ended_parcel_is_410_for_the_house_and_its_photos(api, d):
    owner_upload(api, d)
    for path in (f"/delivery/parcels/{d.done}", f"/delivery/parcels/{d.done}/photos/gate"):
        r = api.get(path, d.token)
        assert r.status_code == 410 and r.json() == ENDED
    assert logs(api, d, "entrance_viewed") == [] and logs(api, d, "photo_viewed") == []


def test_access_ends_the_moment_the_parcel_closes(api, d):
    owner_upload(api, d)
    assert view(api, d).status_code == 200 and photo(api, d).status_code == 200
    api.sql("UPDATE parcels SET status = 'problem', problem_reason = 'gate_locked', access_ends_at = :t "
            "WHERE id = :p", t=api.clock.now, p=d.mine)
    assert view(api, d).status_code == 410 and photo(api, d).status_code == 410


def test_other_partners_parcel_and_yesterday_are_404(api, d):
    for pid in (d.other, d.yesterday):
        assert view(api, d, pid).json() == {"error": "not_found"}
        assert photo(api, d, parcel=pid).status_code == 404


def test_next_day_the_parcel_is_gone(api, d):
    api.clock.advance(hours=9)  # 19:00 UTC = 00:30 the next day in India (session still valid)
    r = view(api, d)
    assert r.status_code == 404 and r.json() == {"error": "not_found"}


# --- photos -------------------------------------------------------------------

def test_partner_gets_the_clean_photo_and_the_view_is_logged(api, d):
    owner_upload(api, d)
    r = photo(api, d)
    assert r.status_code == 200
    assert r.content == photo_clean.clean_jpeg(jpeg_with_metadata())
    assert b"11.1474" not in r.content
    assert r.headers["content-type"] == "image/jpeg"
    assert r.headers["cache-control"] == "private, no-store"
    rows = logs(api, d, "photo_viewed")
    assert rows == [(d.partner, "delivery_partner", d.house_a, d.mine, {"kind": "gate"})]


def test_house_photo_kind_and_png(api, d):
    owner_upload(api, d, "house", PNG, "image/png")
    r = photo(api, d, "house")
    assert r.status_code == 200 and r.content == PNG and r.headers["content-type"] == "image/png"
    assert logs(api, d, "photo_viewed")[0][4] == {"kind": "house"}


@pytest.mark.parametrize("kind", ["gate", "house"])
def test_missing_photo_is_404_and_not_logged(api, d, kind):
    r = photo(api, d, kind)
    assert r.status_code == 404 and r.json() == {"error": "not_found"}
    assert logs(api, d, "photo_viewed") == []


def test_row_without_file_is_404(api, d):
    owner_upload(api, d)
    from app.houses import photo_store
    name = api.scalar("SELECT file_name FROM house_photos WHERE house_id = :h", h=d.house_a)
    photo_store.remove(name)
    assert photo(api, d).status_code == 404 and logs(api, d, "photo_viewed") == []


@pytest.mark.parametrize("kind", ["proof", "selfie", "GATE", "..%2fetc"])
def test_unknown_photo_kind_is_404(api, d, kind):
    assert photo(api, d, kind).status_code == 404


def test_another_houses_photo_is_never_served(api, d):
    # house B's gate photo exists; my open parcel is at house A, which has none
    api.request("PUT", f"/houses/{d.house_b}/photos/gate", None)  # (no token: refused, nothing stored)
    from tests.housedata import token_for
    tb = token_for(api, d.owner_b)
    assert api.request("PUT", f"/houses/{d.house_b}/photos/gate", tb, content=JPEG,
                       headers={"Content-Type": "image/jpeg"}).status_code == 200
    assert photo(api, d).status_code == 404


def test_photo_answer_holds_no_coordinates(api, d):
    owner_upload(api, d)
    r = photo(api, d)
    for value in POINT_A:
        assert str(abs(value)).encode()[2:] not in r.content
