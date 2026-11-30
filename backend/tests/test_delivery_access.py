"""B4 item 5: the partner access rule, Today and History. The most important tests of B4.

The walk reads the delivery router, so every endpoint added later (items 6-8)
is covered automatically: another partner's parcel, yesterday's parcel and a
parcel that does not exist answer 404 on EVERY parcel endpoint; residents and
admins get 403 wrong_role everywhere; no token is 401.
"""

import datetime as dt
import json
import logging
import uuid
from types import SimpleNamespace

import pytest

from app.api.delivery import round_50
from app.api.delivery import router as delivery_router
from app.auth.common import AuthError
from app.delivery import access
from tests.authdata import phone
from tests.deliverydata import OWNER_A, POINT_C, add_parcel, make_dworld, random_id
from tests.housedata import POINT_A, POINT_B
from tests.photodata import JPEG

NOT_FOUND = {"error": "not_found"}
WRONG_ROLE = {"error": "wrong_role"}
NOT_SIGNED_IN = {"error": "not_signed_in"}


def delivery_routes(with_parcel: bool) -> list[tuple[str, str]]:
    out = []
    for route in delivery_router.routes:
        if ("{parcel_id}" in route.path) != with_parcel:
            continue
        for method in sorted(route.methods - {"HEAD"}):
            out.append((method, route.path))
    return out


PARCEL_ROUTES = delivery_routes(True)
ALL_ROUTES = delivery_routes(False) + PARCEL_ROUTES


def fill(path: str, parcel_id) -> str:
    return path.replace("{parcel_id}", str(parcel_id)).replace("{kind}", "gate")


def send(api, method: str, path: str, token: str | None):
    if method == "PUT":  # raw photo bodies (proof)
        return api.request(method, path, token, content=JPEG, headers={"Content-Type": "image/jpeg"})
    if method == "GET":
        return api.request(method, path, token)
    return api.request(method, path, token, json={})


def snapshot(api) -> str:
    """Everything a refused request might change."""
    return "\n".join(
        str(api.scalar(f"SELECT coalesce(json_agg(x ORDER BY x::text)::text, '') FROM {t} x"))
        for t in ("parcels", "parcel_photos", "houses", "house_photos")
    )


def log_count(api) -> int:
    return api.scalar("SELECT count(*) FROM access_log")


@pytest.fixture
def d(api):
    w = make_dworld(api)
    w.log_start = api.scalar("SELECT coalesce(max(id), 0) FROM access_log")  # access_log is append-only
    return w


def new_logs(api, d, action: str):
    return api.sql("SELECT actor_user_id, actor_role::text, house_id, parcel_id, details FROM access_log "
                   "WHERE id > :s AND action = :a ORDER BY id", s=d.log_start, a=action).all()


# --- the walk -----------------------------------------------------------------

def test_the_walk_sees_every_delivery_route(api):
    app_routes = {
        (m.upper(), path) for path, ops in api.client.app.openapi()["paths"].items()
        if path.startswith("/api/v1/delivery") for m in ops
    }
    assert app_routes == {(m, "/api/v1" + p) for m, p in ALL_ROUTES}
    assert ("POST", "/delivery/today") in ALL_ROUTES and ("GET", "/delivery/history") in ALL_ROUTES


@pytest.mark.parametrize("method,path", PARCEL_ROUTES)
@pytest.mark.parametrize("which", ["other", "yesterday", "random", "malformed"])
def test_not_my_parcel_today_is_404_everywhere(api, d, method, path, which):
    target = {"other": d.other, "yesterday": d.yesterday, "random": random_id(), "malformed": "GP-AAA"}[which]
    before, logs = snapshot(api), log_count(api)
    r = send(api, method, fill(path, target), d.token)
    assert r.status_code == 404 and r.json() == NOT_FOUND, r.text
    assert snapshot(api) == before and log_count(api) == logs


@pytest.mark.parametrize("method,path", ALL_ROUTES)
@pytest.mark.parametrize("who", ["token_resident", "token_owner_a", "token_admin"])
def test_residents_and_admins_get_wrong_role_everywhere(api, d, method, path, who):
    before = snapshot(api)
    r = send(api, method, fill(path, d.mine), getattr(d, who))
    assert r.status_code == 403 and r.json() == WRONG_ROLE, r.text
    assert snapshot(api) == before


@pytest.mark.parametrize("method,path", ALL_ROUTES)
def test_blocked_partner_and_no_token_are_not_signed_in(api, d, method, path):
    # B2's sign-in check refuses a blocked partner's token before any delivery code runs (401).
    for token in (d.token_blocked, None):
        r = send(api, method, fill(path, d.mine), token)
        assert r.status_code == 401 and r.json() == NOT_SIGNED_IN, r.text


# --- the rule itself (access.py) ---------------------------------------------

def _user(api, n, role="delivery_partner"):
    uid = api.scalar("SELECT id FROM users WHERE phone_e164 = :p", p=phone(n))
    return SimpleNamespace(id=uid, role=role)


def test_rule_open_ended_and_none(api, d):
    me = _user(api, 11)
    with api.engine.begin() as c:
        assert access.access_for(c, me, d.mine, api.clock.now) == access.OPEN
        assert access.access_for(c, me, d.done, api.clock.now) == access.ENDED
        for pid in (d.other, d.yesterday, random_id(), "nonsense", None, uuid.UUID(str(d.mine)).hex):
            assert access.access_for(c, me, pid, api.clock.now) is None
        p = access.parcel_for(c, me, str(d.mine), api.clock.now)
        assert p.house_id == d.house_a and p.status == "assigned"


def test_rule_an_assigned_parcel_with_an_end_is_ended(api, d):
    api.sql("UPDATE parcels SET access_ends_at = :t WHERE id = :p", t=api.clock.now, p=d.mine)
    with api.engine.begin() as c:
        assert access.access_for(c, _user(api, 11), d.mine, api.clock.now) == access.ENDED


def test_rule_today_is_the_date_in_kolkata(api, d):
    me = _user(api, 11)
    with api.engine.begin() as c:
        late = dt.datetime.combine(d.today, dt.time(18, 29), dt.UTC)  # 23:59 in India: still today
        assert access.access_for(c, me, d.mine, late) == access.OPEN
        assert access.access_for(c, me, d.mine, late + dt.timedelta(minutes=1)) is None  # 00:00 next day
        early = dt.datetime.combine(d.today, dt.time(0, 0), dt.UTC) - dt.timedelta(hours=5, minutes=31)
        assert access.access_for(c, me, d.mine, early) is None  # 23:59 the day before in India
        assert access.access_for(c, me, d.mine, early + dt.timedelta(minutes=1)) == access.OPEN


@pytest.mark.parametrize("n,role", [(13, "delivery_partner"), (31, "resident"), (1, "admin"), (21, "resident")])
def test_rule_refuses_everyone_but_approved_partners(api, d, n, role):
    with api.engine.begin() as c, pytest.raises(AuthError) as exc:
        access.parcel_for(c, _user(api, n, role), d.mine, api.clock.now)
    assert (exc.value.status, exc.value.code) == (403, "wrong_role")


def test_rule_refuses_a_partner_blocked_after_signing_in(api, d):
    api.sql("UPDATE delivery_partners SET status = 'blocked' WHERE user_id = :u", u=d.partner)
    with api.engine.begin() as c, pytest.raises(AuthError) as exc:
        access.parcel_for(c, _user(api, 11), d.mine, api.clock.now)
    assert exc.value.status == 403


# --- Today -----------------------------------------------------------------------

def today(api, token, body=None):
    return api.post("/delivery/today", body, token)


TODAY_KEYS = {"parcel_id", "status", "label_checked", "recipient_name", "house_code", "house_name", "road",
              "area", "pin_code", "landmarks", "resident_phone_last4"}


def test_today_lists_only_my_parcels_for_today(api, d):
    r = today(api, d.token)
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["date"] == d.today.isoformat()
    ids = [p["parcel_id"] for p in body["parcels"]]
    assert ids == [str(d.mine), str(d.done)]  # open first, then done; not other's, not yesterday's
    first = body["parcels"][0]
    assert set(first) == TODAY_KEYS  # no distance without "from"
    assert first["resident_phone_last4"] == phone(OWNER_A)[-4:]
    assert first["house_code"] == "GP-AAA-AAA-AAA" and first["landmarks"] == ["Blue gate"]
    assert first["status"] == "assigned" and first["label_checked"] is False
    assert body["parcels"][1]["status"] == "delivered"


def test_today_has_no_coordinates_anywhere(api, d, caplog):
    caplog.set_level(logging.DEBUG)
    r = today(api, d.token, {"from": {"lat": POINT_C[0], "lon": POINT_C[1]}})
    text = r.text
    for value in (*POINT_A, *POINT_B, *POINT_C):
        assert str(abs(value))[2:6] not in text, value
        assert str(value) not in caplog.text
    for key in ("lat", "lon", "entrance", "point", "latitude", "longitude"):
        assert f'"{key}"' not in text
    for n in (11, 21, 22, 23):
        assert phone(n) not in text and phone(n) not in caplog.text
    ((*_, details),) = new_logs(api, d, "today_list_viewed")
    assert details == {"count": 2}


def test_today_writes_one_log_row(api, d):
    today(api, d.token)
    rows = new_logs(api, d, "today_list_viewed")
    assert len(rows) == 1
    actor, role, house, parcel, details = rows[0]
    assert actor == d.partner and role == "delivery_partner" and house is None and parcel is None
    assert details == {"count": 2}


def _distance(api, house, point) -> float:
    return api.scalar(
        "SELECT ST_Distance(entrance_point, ST_GeogFromText(:pt)) FROM houses WHERE id = :h",
        pt=f"SRID=4326;POINT({point[1]} {point[0]})", h=house,
    )


def test_today_distance_rounded_to_50_m_for_open_parcels_only(api, d):
    origin = (POINT_A[0] + 0.004, POINT_A[1])  # about 440 m north of house A
    r = today(api, d.token, {"from": {"lat": origin[0], "lon": origin[1]}})
    mine, done = r.json()["parcels"]
    assert mine["distance_m"] == round_50(_distance(api, d.house_a, origin)) == 450
    assert "distance_m" not in done


def test_today_open_parcels_nearest_first(api, d):
    near_a = add_parcel(api, d.house_b, d.partner, d.today, "Second Open")  # house B: far from A
    r = today(api, d.token, {"from": {"lat": POINT_B[0], "lon": POINT_B[1]}})
    ids = [p["parcel_id"] for p in r.json()["parcels"]]
    assert ids == [str(near_a), str(d.mine), str(d.done)]
    r = today(api, d.token, {"from": {"lat": POINT_A[0], "lon": POINT_A[1]}})
    assert [p["parcel_id"] for p in r.json()["parcels"]] == [str(d.mine), str(near_a), str(d.done)]
    assert r.json()["parcels"][0]["distance_m"] == 0


@pytest.mark.parametrize("metres,expected", [(0, 0), (24.9, 0), (25, 50), (74.9, 50), (75, 100),
                                             (449.99, 450), (1234.5, 1250), (2975, 3000)])
def test_round_50(metres, expected):
    assert round_50(metres) == expected


@pytest.mark.parametrize("body,fields", [
    ({"from": {"lat": 0.1}}, ["from"]),
    ({"from": {"lat": 91, "lon": 0}}, ["from"]),
    ({"from": {"lat": "0", "lon": "0"}}, ["from"]),
    ({"from": [0, 0]}, ["from"]),
    ({"position": {"lat": 0, "lon": 0}}, ["unknown_field"]),
])
def test_today_bad_from_is_422_naming_the_field_only(api, d, body, fields):
    r = today(api, d.token, body)
    assert r.status_code == 422 and r.json() == {"error": "invalid_request", "fields": fields}
    assert new_logs(api, d, "today_list_viewed") == []


@pytest.mark.parametrize("body", [None, {}, {"from": None}])
def test_today_without_a_position_is_fine(api, d, body):
    r = today(api, d.token, body)
    assert r.status_code == 200 and all("distance_m" not in p for p in r.json()["parcels"])


def test_today_is_a_post_so_the_position_never_goes_in_a_url(api, d):
    assert api.get("/delivery/today", d.token).status_code == 405


def test_other_partner_sees_only_their_parcel(api, d):
    ids = [p["parcel_id"] for p in today(api, d.token_other).json()["parcels"]]
    assert ids == [str(d.other)]


# --- History -----------------------------------------------------------------------

def history(api, token, days=None):
    return api.get("/delivery/history" + (f"?days={days}" if days is not None else ""), token)


def test_history_lists_my_delivered_and_problem_parcels_with_names_and_times_only(api, d):
    problem = add_parcel(api, d.house_a, d.partner, d.today - dt.timedelta(days=2), "Old Problem",
                         status="problem", ended_at=api.clock.now - dt.timedelta(days=2), reason="gate_locked")
    add_parcel(api, d.house_c, d.other_partner, d.today, "Not Mine", status="delivered",
               ended_at=api.clock.now, handed_to="resident")
    r = history(api, d.token)
    assert r.status_code == 200, r.text
    items = r.json()["parcels"]
    assert [i["recipient_name"] for i in items] == ["Bala B", "Old Problem"]  # newest first; open ones not shown
    assert set(items[0]) == {"recipient_name", "house_name", "status", "handed_to", "problem_reason", "at"}
    assert items[0]["status"] == "delivered" and items[0]["handed_to"] == "neighbour"
    assert items[1]["status"] == "problem" and items[1]["problem_reason"] == "gate_locked"
    assert "Demo Road" not in r.text and "676121" not in r.text and "GP-" not in r.text
    assert problem


def test_history_days_window(api, d):
    add_parcel(api, d.house_a, d.partner, d.today - dt.timedelta(days=10), "Ten Days",
               status="delivered", ended_at=api.clock.now - dt.timedelta(days=10), handed_to="resident")
    assert len(history(api, d.token, 7).json()["parcels"]) == 1
    assert len(history(api, d.token, 30).json()["parcels"]) == 2
    assert len(history(api, d.token, 1).json()["parcels"]) == 1


@pytest.mark.parametrize("days", ["0", "31", "abc", "-1", "7.5", ""])
def test_history_days_must_be_1_to_30(api, d, days):
    r = history(api, d.token, days)
    assert r.status_code == 422 and r.json() == {"error": "invalid_request", "fields": ["days"]}


def test_history_writes_no_coordinates_or_numbers(api, d):
    text = history(api, d.token).text
    assert "lat" not in text and all(phone(n)[-4:] not in text for n in (21, 22, 23))
    assert json.loads(text)
