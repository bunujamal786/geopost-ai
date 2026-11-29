"""B3 item 3: who may see which house. The most important tests of B3.

The walk tests read the houses router, so every endpoint added later is
covered automatically: a stranger gets 404 not_found for every method and
path, members get 403 owner_only for every change, partners and admins get
403 wrong_role everywhere.
"""

import logging
import uuid

import pytest

from app.api.houses import router as houses_router
from tests.authdata import phone
from tests.housedata import POINT_A, POINT_B, add_member, make_world

NOT_FOUND = {"error": "not_found"}
OWNER_ONLY = {"error": "owner_only"}
WRONG_ROLE = {"error": "wrong_role"}

# A tiny but complete JPEG (1x1), used as a body for photo uploads.
TINY_JPEG = bytes.fromhex(
    "ffd8ffe000104a46494600010100000100010000ffdb004300080606070605080707070909080a0c140d0c0b0b0c19"
    "12130f141d1a1f1e1d1a1c1c20242e2720222c231c1c2837292c30313434341f27393d38323c2e333432ffc0000b08"
    "0001000101011100ffc4001f0000010501010101010100000000000000000102030405060708090a0bffc400b51000"
    "02010303020403050504040000017d01020300041105122131410613516107227114328191a1082342b1c11552d1f0"
    "2433627282090a161718191a25262728292a3435363738393a434445464748494a535455565758595a636465666768"
    "696a737475767778797a838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3"
    "c4c5c6c7c8c9cad2d3d4d5d6d7d8d9dae1e2e3e4e5e6e7e8e9eaf1f2f3f4f5f6f7f8f9faffda0008010100003f00fb"
    "d3ffd9"
)


def house_routes(with_house_id: bool = True) -> list[tuple[str, str]]:
    out = []
    for route in houses_router.routes:
        if ("{house_id}" in route.path) != with_house_id:
            continue
        for method in sorted(route.methods - {"HEAD"}):
            out.append((method, route.path))
    return out


HOUSE_ROUTES = house_routes()
WRITE_ROUTES = [(m, p) for m, p in HOUSE_ROUTES if m != "GET"]
ALL_ROUTES = house_routes(False) + HOUSE_ROUTES


def fill(path: str, house_id, member_id=None) -> str:
    return (
        path.replace("{house_id}", str(house_id))
        .replace("{kind}", "gate")
        .replace("{member_id}", str(member_id or uuid.uuid4()))
    )


def send(api, method: str, path: str, token: str):
    if method == "PUT" and "/photos/" in path:
        return api.request(method, path, token, content=TINY_JPEG, headers={"Content-Type": "image/jpeg"})
    return api.request(method, path, token, json=None if method == "GET" else {})


def snapshot(api, house_id) -> str:
    """Everything stored about a house, to prove a refused request changed nothing."""
    return "\n".join(
        str(api.scalar(f"SELECT coalesce(json_agg(x ORDER BY x::text)::text, '') FROM {t} x WHERE {col} = :h",
                       h=house_id))
        for t, col in (("houses", "id"), ("household_members", "house_id"), ("house_photos", "house_id"))
    )


@pytest.fixture
def w(api):
    return make_world(api)


# --- the walk -----------------------------------------------------------------

def test_the_walk_sees_every_house_route(api):
    """Every /houses route of the real app is in the houses router (so it is walked)."""
    app_routes = {
        (m.upper(), path) for path, ops in api.client.app.openapi()["paths"].items()
        if "/houses" in path for m in ops
    }
    walked = {(m, "/api/v1" + p) for m, p in ALL_ROUTES}
    assert app_routes == walked
    assert ("GET", "/houses/{house_id}") in HOUSE_ROUTES


@pytest.mark.parametrize("method,path", HOUSE_ROUTES)
def test_stranger_gets_404_on_another_residents_house(api, w, method, path):
    before = snapshot(api, w.house_b)
    r = send(api, method, fill(path, w.house_b, w.b_owner_row), w.token_a)
    assert r.status_code == 404 and r.json() == NOT_FOUND
    assert snapshot(api, w.house_b) == before


@pytest.mark.parametrize("method,path", WRITE_ROUTES)
@pytest.mark.parametrize("who", ["id_only", "id_and_entrance"])
def test_members_cannot_change_anything(api, w, method, path, who):
    token = w.token_only if who == "id_only" else w.token_entr
    before = snapshot(api, w.house_b)
    r = send(api, method, fill(path, w.house_b, w.b_owner_row), token)
    assert r.status_code == 403 and r.json() == OWNER_ONLY
    assert snapshot(api, w.house_b) == before


def test_there_are_write_routes_to_walk():
    assert ("PATCH", "/houses/{house_id}") in WRITE_ROUTES


@pytest.mark.parametrize("method,path", HOUSE_ROUTES)
@pytest.mark.parametrize("bad_id", ["random", "not-a-uuid", "GP-BBB-BBB-BBB", "1"])
def test_unknown_or_malformed_house_gets_the_same_404(api, w, method, path, bad_id):
    house_id = uuid.uuid4() if bad_id == "random" else bad_id
    r = send(api, method, fill(path, house_id), w.token_a)
    assert r.status_code == 404 and r.json() == NOT_FOUND


@pytest.mark.parametrize("method,path", HOUSE_ROUTES)
def test_unlinked_household_row_sees_nothing(api, w, method, path):
    # A row with A's last 4 digits but no user_id link does not give access.
    add_member(api, w.house_b, None, "id_and_entrance", name="Invited A", last4=phone(1)[-4:])
    r = send(api, method, fill(path, w.house_b, w.b_owner_row), w.token_a)
    assert r.status_code == 404 and r.json() == NOT_FOUND


@pytest.mark.parametrize("method,path", ALL_ROUTES)
@pytest.mark.parametrize("who", ["partner", "admin"])
def test_partners_and_admins_get_wrong_role(api, w, method, path, who):
    token = w.token_partner if who == "partner" else w.token_admin
    before = snapshot(api, w.house_b)
    r = send(api, method, fill(path, w.house_b, w.b_owner_row), token)
    assert r.status_code == 403 and r.json() == WRONG_ROLE
    assert snapshot(api, w.house_b) == before


@pytest.mark.parametrize("method,path", ALL_ROUTES)
def test_no_token_is_not_signed_in(api, w, method, path):
    r = send(api, method, fill(path, w.house_b, w.b_owner_row), "")
    assert r.status_code == 401 and r.json() == {"error": "not_signed_in"}


# --- list -----------------------------------------------------------------

def _codes(api, token):
    r = api.get("/houses", token=token)
    assert r.status_code == 200
    return {h["house_code"]: h for h in r.json()["houses"]}


def test_list_shows_only_my_houses_and_my_access(api, w):
    assert set(_codes(api, w.token_a)) == {"GP-AAA-AAA-AAA"}
    assert _codes(api, w.token_b)["GP-BBB-BBB-BBB"]["my_access"] == "owner"
    assert set(_codes(api, w.token_only)) == {"GP-BBB-BBB-BBB"}
    assert _codes(api, w.token_only)["GP-BBB-BBB-BBB"]["my_access"] == "id_only"
    assert _codes(api, w.token_entr)["GP-BBB-BBB-BBB"]["my_access"] == "id_and_entrance"


def test_list_item_fields_and_no_points(api, w):
    item = _codes(api, w.token_b)["GP-BBB-BBB-BBB"]
    assert set(item) == {"id", "house_code", "house_name", "address", "my_access", "verification_status"}
    assert item["address"] == {"road": "Demo Road", "area": "Demo Area", "pin": "676121"}
    assert item["verification_status"] == "pending"
    body = api.get("/houses", token=w.token_b).text
    assert str(POINT_B[0]) not in body and str(POINT_B[1]) not in body


def test_owner_listed_once_even_with_an_owner_member_row(api, w):
    r = api.get("/houses", token=w.token_b).json()["houses"]
    assert [h["house_code"] for h in r] == ["GP-BBB-BBB-BBB"]


# --- detail ---------------------------------------------------------------

SUMMARY_KEYS = {"id", "house_code", "house_name", "address", "my_access", "verification_status"}
ENTRANCE_KEYS = {"entrance", "entrance_note", "landmarks", "photos"}
OWNER_KEYS = {"delivery_consent", "calls_allowed", "entrance_source", "has_inside_reading",
              "has_entrance_reading", "qr_token"}


def test_owner_sees_everything_but_gps_readings(api, w):
    r = api.get(f"/houses/{w.house_b}", token=w.token_b)
    assert r.status_code == 200
    body = r.json()
    assert set(body) == SUMMARY_KEYS | ENTRANCE_KEYS | OWNER_KEYS
    assert body["entrance"] == {"lat": POINT_B[0], "lon": POINT_B[1]}
    assert body["photos"] == {"gate": False, "house": False}
    assert body["entrance_source"] == "resident_confirmed"
    assert body["has_inside_reading"] is False and body["has_entrance_reading"] is False


def test_id_and_entrance_member_sees_entrance_but_no_owner_fields(api, w):
    body = api.get(f"/houses/{w.house_b}", token=w.token_entr).json()
    assert set(body) == SUMMARY_KEYS | ENTRANCE_KEYS
    assert body["my_access"] == "id_and_entrance"
    assert body["landmarks"] == ["Blue gate"]


def test_id_only_member_sees_no_entrance_note_landmarks_or_photos(api, w):
    r = api.get(f"/houses/{w.house_b}", token=w.token_only)
    assert r.status_code == 200
    assert set(r.json()) == SUMMARY_KEYS
    assert str(POINT_B[0]) not in r.text and "Ring the bell" not in r.text and "Blue gate" not in r.text


def test_full_member_row_is_treated_as_id_and_entrance(api, w):
    add_member(api, w.house_a, w.m_only, "full", name="Full Row")
    body = api.get(f"/houses/{w.house_a}", token=w.token_only).json()
    assert body["my_access"] == "id_and_entrance"
    assert set(body) == SUMMARY_KEYS | ENTRANCE_KEYS


def test_entrance_has_5_decimals(api, w):
    api.sql("UPDATE houses SET entrance_point = ST_GeogFromText('SRID=4326;POINT(0.0246812 -0.0789149)') "
            "WHERE id = :h", h=w.house_b)
    assert api.get(f"/houses/{w.house_b}", token=w.token_b).json()["entrance"] == {
        "lat": -0.07891, "lon": 0.02468}


def test_no_coordinates_or_phone_in_logs(api, w, caplog):
    caplog.set_level(logging.DEBUG)
    api.get("/houses", token=w.token_b)
    api.get(f"/houses/{w.house_b}", token=w.token_b)
    api.get(f"/houses/{w.house_b}", token=w.token_entr)
    api.get(f"/houses/{w.house_b}", token=w.token_a)
    for value in (*POINT_A, *POINT_B):
        assert str(value) not in caplog.text
    for n in range(1, 7):
        assert phone(n) not in caplog.text
