"""B3 item 4: register and edit a house, verify-house. Fake data near 0°, 0°."""

import copy
import json
import logging
import re

import pytest

from app import manage
from app.houses import codes
from tests.authdata import make_user, phone
from tests.housedata import make_house, token_for

ENTRANCE = {"lat": -0.01234, "lon": 0.04567}
READING = {"lat": -0.01299, "lon": 0.04511, "accuracy_m": 7.5, "captured_at": "2026-11-27T09:58:00Z"}
GOOD = {
    "house_name": "  Qwerty Villa ", "road": "Asdfgh Road", "area": "Zxcvb Area", "pin_code": "676121",
    "entrance": ENTRANCE, "entrance_note": "Green gate.", "landmarks": ["Blue gate", "Big tree"],
    "delivery_consent": True, "calls_allowed": False,
}
CODE_RE = re.compile(r"^GP-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{3}(-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{3}){2}$")


@pytest.fixture
def me(api):
    user = make_user(api, 1, password=None, name="Resident One")
    return user, token_for(api, user)


def register(api, token, body=None, **changes):
    body = copy.deepcopy(GOOD if body is None else body)
    body.update(changes)
    return api.request("POST", "/houses", token, json=body)


def patch(api, token, house_id, body):
    return api.request("PATCH", f"/houses/{house_id}", token, json=body)


def last_log(api):
    return api.sql("SELECT action, actor_user_id, house_id, details FROM access_log ORDER BY id DESC LIMIT 1").one()


# --- register -------------------------------------------------------------

def test_register_happy_path(api, me):
    user, token = me
    r = register(api, token)
    assert r.status_code == 201, r.text
    body = r.json()
    assert CODE_RE.fullmatch(body["house_code"])
    assert len(body["qr_token"]) == 48
    assert body["house_name"] == "Qwerty Villa"  # trimmed
    assert body["my_access"] == "owner" and body["verification_status"] == "pending"
    assert body["entrance"] == ENTRANCE and body["entrance_source"] == "resident_confirmed"
    assert body["landmarks"] == ["Blue gate", "Big tree"]
    assert body["delivery_consent"] is True and body["calls_allowed"] is False
    assert body["has_inside_reading"] is False and body["has_entrance_reading"] is False
    row = api.sql(
        "SELECT delivery_consent_changed_at, calls_allowed_changed_at FROM houses WHERE id = :h", h=body["id"]
    ).one()
    assert row == (api.clock.now, api.clock.now)
    owner_row = api.sql(
        "SELECT user_id, relationship::text, access_level::text, phone_last4, name FROM household_members "
        "WHERE house_id = :h", h=body["id"]
    ).all()
    assert owner_row == [(user, "owner", "full", phone(1)[-4:], "Resident One")]
    action, actor, house, details = last_log(api)
    assert (action, actor, str(house)) == ("house_registered", user, body["id"])
    assert details == {"entrance_source": "resident_confirmed", "inside_reading": False,
                       "entrance_reading": False}
    assert api.get(f"/houses/{body['id']}", token=token).json() == body


def test_register_with_both_readings_keeps_three_values_apart(api, me):
    _, token = me
    r = register(api, token, inside_reading=READING, entrance_reading=dict(READING, lat=-0.01201),
                 entrance_source="gps_reading")
    assert r.status_code == 201, r.text
    body = r.json()
    assert body["has_inside_reading"] and body["has_entrance_reading"]
    assert body["entrance_source"] == "gps_reading"
    assert "-0.01299" not in r.text and "-0.01201" not in r.text  # reading points never returned
    row = api.sql(
        "SELECT round(ST_Y(inside_point::geometry)::numeric, 5), inside_accuracy_m, "
        "round(ST_Y(entrance_gps_point::geometry)::numeric, 5), round(ST_Y(entrance_point::geometry)::numeric, 5) "
        "FROM houses WHERE id = :h", h=body["id"]
    ).one()
    assert [float(x) for x in row] == [-0.01299, 7.5, -0.01201, -0.01234]


def test_hand_placed_pin_without_source_is_resident_confirmed(api, me):
    _, token = me
    body = register(api, token, inside_reading=READING).json()
    assert body["entrance_source"] == "resident_confirmed"


BAD_VALUES = [
    ("house_name", None), ("house_name", ""), ("house_name", "   "), ("house_name", "x" * 61),
    ("house_name", 12), ("house_name", "Bad\x00Name"), ("road", "x" * 81), ("road", ""),
    ("area", "x" * 81), ("area", None),
    ("pin_code", "012345"), ("pin_code", "67612"), ("pin_code", "6761211"), ("pin_code", 676121),
    ("pin_code", "67612A"), ("pin_code", "６７６１２１"),
    ("entrance", None), ("entrance", {"lat": 91, "lon": 0}), ("entrance", {"lat": 0, "lon": 181}),
    ("entrance", {"lat": "0", "lon": 0}), ("entrance", {"lat": 0}), ("entrance", [0, 0]),
    ("entrance", {"lat": True, "lon": 0}), ("entrance", {"lat": 0, "lon": 0, "alt": 3}),
    ("entrance_source", "map_centre"), ("entrance_note", "x" * 201), ("entrance_note", 5),
    ("landmarks", ["a"] * 7), ("landmarks", ["x" * 41]), ("landmarks", ["Blue gate", "blue GATE"]),
    ("landmarks", [""]), ("landmarks", "Blue gate"), ("landmarks", [3]),
    ("delivery_consent", None), ("delivery_consent", "yes"), ("delivery_consent", 1),
    ("calls_allowed", 0),
    ("inside_reading", {"lat": 0, "lon": 0, "accuracy_m": 5}),  # partial
    ("inside_reading", {"lat": 0, "lon": 0, "captured_at": "2026-11-27T09:58:00Z"}),
    ("inside_reading", dict(READING, accuracy_m=1001)), ("inside_reading", dict(READING, accuracy_m=-1)),
    ("inside_reading", dict(READING, captured_at="2026-11-27T10:05:01Z")),  # > 5 min in the future
    ("inside_reading", dict(READING, captured_at="2026-11-27T09:58:00")),  # no time zone
    ("inside_reading", dict(READING, captured_at="yesterday")),
    ("entrance_reading", dict(READING, lat=-91)), ("entrance_reading", "gps"),
]


@pytest.mark.parametrize("field,value", BAD_VALUES)
def test_every_rule_is_checked_and_values_are_not_echoed(api, me, field, value, caplog):
    _, token = me
    caplog.set_level(logging.DEBUG)
    r = register(api, token, **{field: value})
    assert r.status_code == 422, (field, value)
    assert r.json() == {"error": "invalid_request", "fields": [field]}
    assert api.scalar("SELECT count(*) FROM houses") == 0
    for secret in ("-0.01234", "0.04567", "Qwerty"):
        assert secret not in r.text and secret not in caplog.text


@pytest.mark.parametrize("field", ["house_name", "road", "area", "pin_code", "entrance",
                                   "delivery_consent", "calls_allowed"])
def test_required_fields(api, me, field):
    _, token = me
    body = {k: v for k, v in GOOD.items() if k != field}
    r = register(api, token, body)
    assert r.status_code == 422 and r.json()["fields"] == [field]


def test_several_bad_fields_are_all_named(api, me):
    _, token = me
    r = register(api, token, road="", pin_code="1", surprise=1)
    assert r.json() == {"error": "invalid_request", "fields": ["pin_code", "road", "unknown_field"]}


def test_limits_accept_the_edges(api, me):
    _, token = me
    r = register(api, token, house_name="x" * 60, road="y" * 80, area="z" * 80, pin_code="999999",
                 entrance_note="n" * 200, landmarks=["l" * 40] + [f"Mark {i}" for i in range(5)],
                 entrance={"lat": 90, "lon": -180},
                 inside_reading=dict(READING, accuracy_m=1000, captured_at="2026-11-27T10:05:00Z"))
    assert r.status_code == 201, r.text


def test_empty_note_and_no_landmarks(api, me):
    _, token = me
    body = register(api, token, entrance_note="   ", landmarks=[]).json()
    assert body["entrance_note"] is None and body["landmarks"] == []


def test_body_must_be_a_json_object(api, me):
    _, token = me
    r = api.request("POST", "/houses", token, json=[GOOD])
    assert r.status_code == 422 and r.json() == {"error": "invalid_request"}


def test_sixth_house_is_refused(api, me):
    user, token = me
    for _ in range(5):
        assert register(api, token).status_code == 201
    r = register(api, token)
    assert r.status_code == 409 and r.json() == {"error": "too_many_houses"}
    assert api.scalar("SELECT count(*) FROM houses WHERE owner_user_id = :u", u=user) == 5


def test_house_ids_are_unique_and_a_clash_is_retried(api, me, monkeypatch):
    user, token = me
    make_house(api, user, "GP-AAA-BBB-CCC")
    fake = iter(["GP-AAA-BBB-CCC", "GP-AAA-BBB-CCC", "GP-ZZZ-222-333"])
    monkeypatch.setattr(codes, "generator", lambda: next(fake))
    r = register(api, token)
    assert r.status_code == 201 and r.json()["house_code"] == "GP-ZZZ-222-333"


def test_random_codes_use_the_alphabet():
    made = {codes.random_code() for _ in range(300)}
    assert len(made) == 300 and all(CODE_RE.fullmatch(c) for c in made)
    assert not set("".join(made)) & set("01OI")


# --- edit -----------------------------------------------------------------

@pytest.fixture
def house(api, me):
    _, token = me
    body = register(api, token).json()
    api.sql("UPDATE houses SET verification_status = 'verified' WHERE id = :h", h=body["id"])
    return body


@pytest.mark.parametrize(
    "change",
    [
        {"house_name": "New Name"}, {"road": "New Road"}, {"area": "New Area"}, {"pin_code": "673001"},
        {"entrance_note": "New note"}, {"entrance_note": None},
        {"entrance": {"lat": -0.02, "lon": 0.03}},
    ],
)
def test_edit_sets_pending_and_keeps_house_id_and_qr(api, me, house, change):
    _, token = me
    r = patch(api, token, house["id"], change)
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["verification_status"] == "pending"
    assert body["house_code"] == house["house_code"] and body["qr_token"] == house["qr_token"]
    address = {"road": "road", "area": "area", "pin_code": "pin"}
    for key, value in change.items():
        assert (body["address"][address[key]] if key in address else body[key]) == value


def test_edit_details_log_names_fields_only(api, me, house):
    user, token = me
    patch(api, token, house["id"], {"house_name": "Secret Name", "pin_code": "673001"})
    action, actor, house_id, details = last_log(api)
    assert (action, actor, str(house_id)) == ("house_details_changed", user, house["id"])
    assert details == {"fields": ["house_name", "pin_code"]}


def test_moving_the_entrance_without_source_is_resident_confirmed(api, me):
    _, token = me
    house = register(api, token, entrance_source="gps_reading").json()
    body = patch(api, token, house["id"], {"entrance": {"lat": -0.02, "lon": 0.03}}).json()
    assert body["entrance_source"] == "resident_confirmed"
    action, _, _, details = last_log(api)
    assert action == "entrance_moved" and details == {"entrance_source": "resident_confirmed"}
    assert "0.03" not in json.dumps(details)


def test_moving_the_entrance_with_readings(api, me, house):
    _, token = me
    body = patch(api, token, house["id"], {
        "entrance": {"lat": -0.02, "lon": 0.03}, "entrance_source": "gps_reading",
        "entrance_reading": READING, "inside_reading": READING,
    }).json()
    assert body["has_entrance_reading"] and body["has_inside_reading"]
    body = patch(api, token, house["id"], {"entrance": {"lat": -0.02, "lon": 0.03},
                                           "inside_reading": None}).json()
    assert body["has_entrance_reading"] and not body["has_inside_reading"]  # null clears, absent keeps


@pytest.mark.parametrize(
    "body,fields",
    [
        ({"entrance_reading": READING}, ["entrance"]),
        ({"entrance_source": "gps_reading"}, ["entrance"]),
        ({"entrance": ENTRANCE, "inside_reading": {"lat": 0, "lon": 0, "accuracy_m": 5}}, ["inside_reading"]),
        ({"house_name": None}, ["house_name"]),
        ({"pin_code": "012345"}, ["pin_code"]),
        ({"house_code": "GP-AAA-AAA-AAA"}, ["unknown_field"]),
        ({"qr_token": "x" * 48}, ["unknown_field"]),
        ({"landmarks": ["a"]}, ["unknown_field"]),  # landmarks have their own endpoint
        ({"verification_status": "verified"}, ["unknown_field"]),
    ],
)
def test_bad_edits_change_nothing(api, me, house, body, fields):
    _, token = me
    r = patch(api, token, house["id"], body)
    assert r.status_code == 422 and r.json() == {"error": "invalid_request", "fields": fields}
    after = api.get(f"/houses/{house['id']}", token=token).json()
    assert after["verification_status"] == "verified"
    assert {k: v for k, v in after.items() if k != "verification_status"} == {
        k: v for k, v in house.items() if k != "verification_status"}


def test_empty_edit_is_refused(api, me, house):
    _, token = me
    r = patch(api, token, house["id"], {})
    assert r.status_code == 422 and r.json() == {"error": "invalid_request"}


def test_no_coordinates_in_logs_while_registering_and_editing(api, me, caplog):
    _, token = me
    caplog.set_level(logging.DEBUG)
    house = register(api, token, inside_reading=READING).json()
    patch(api, token, house["id"], {"entrance": {"lat": -0.03333, "lon": 0.04444}, "entrance_reading": READING})
    for value in ("-0.01234", "0.04567", "-0.01299", "0.04511", "-0.03333", "0.04444"):
        assert value not in caplog.text
    details = " ".join(str(d) for d in api.sql("SELECT details FROM access_log").scalars())
    for value in ("0.01234", "0.04567", "0.01299", "0.03333"):
        assert value not in details


# --- verify-house (console) --------------------------------------------------

def run_manage(api, *argv):
    with api.engine.begin() as conn:
        return manage.run(conn, list(argv), api.clock.now)


@pytest.mark.parametrize("status", ["verified", "needs_retake", "pending"])
def test_verify_house_sets_status_and_logs(api, me, house, status):
    out = run_manage(api, "verify-house", "--code", house["house_code"], "--status", status)
    assert out == f"House {house['house_code']} is now {status}."
    assert api.scalar("SELECT verification_status::text FROM houses WHERE id = :h", h=house["id"]) == status
    action, actor, house_id, details = last_log(api)
    assert (action, actor, str(house_id), details) == ("house_verification_changed", None, house["id"],
                                                       {"status": status})


@pytest.mark.parametrize("code", ["GP-ZZZ-ZZZ-ZZZ", "GP-1", "rose cottage"])
def test_verify_house_refuses_unknown_codes(api, me, house, code):
    with pytest.raises(manage.ManageError):
        run_manage(api, "verify-house", "--code", code, "--status", "verified")


def test_verify_house_refuses_other_statuses(api, me, house):
    with pytest.raises(SystemExit):
        run_manage(api, "verify-house", "--code", house["house_code"], "--status", "approved")


def test_verify_house_refused_outside_dev(api, monkeypatch, capsys):
    monkeypatch.setenv("APP_ENV", "production")
    from app import config
    config.get_settings.cache_clear()
    monkeypatch.setattr(manage, "transaction", lambda: pytest.fail("touched the database"))
    assert manage.main(["verify-house", "--code", "GP-AAA-AAA-AAA", "--status", "verified"]) == 1
    assert "Refused" in capsys.readouterr().err
    config.get_settings.cache_clear()
