"""B3 item 5: landmarks and the two choices (delivery consent, calls)."""

import pytest

from tests.housedata import make_world


@pytest.fixture
def w(api):
    world = make_world(api)
    api.sql("UPDATE houses SET verification_status = 'verified' WHERE id = :h", h=world.house_b)
    return world


def put(api, token, house_id, what, body):
    return api.request("PUT", f"/houses/{house_id}/{what}", token, json=body)


def logs(api, action):
    # access_log is append-only: rows from earlier tests stay (links NULL), so
    # look only at rows that point at a house of this test.
    return api.sql("SELECT actor_user_id, house_id, details FROM access_log WHERE action = :a "
                   "AND house_id IS NOT NULL ORDER BY id", a=action).all()


# --- landmarks ----------------------------------------------------------------

def test_landmarks_replace_the_list(api, w):
    r = put(api, w.token_b, w.house_b, "landmarks", {"landmarks": ["  Mosque ", "Tea shop"]})
    assert r.status_code == 200 and r.json()["landmarks"] == ["Mosque", "Tea shop"]
    assert r.json()["verification_status"] == "verified"  # landmarks do not reset verification
    r = put(api, w.token_b, w.house_b, "landmarks", {"landmarks": []})
    assert r.json()["landmarks"] == []
    assert [(a, h, d) for a, h, d in logs(api, "landmarks_changed")] == [
        (w.b, w.house_b, {"count": 2}), (w.b, w.house_b, {"count": 0})]


def test_landmark_text_is_never_logged(api, w):
    put(api, w.token_b, w.house_b, "landmarks", {"landmarks": ["Zqxj Bakery"]})
    assert "Zqxj" not in str(api.sql("SELECT details FROM access_log WHERE house_id IS NOT NULL").scalars().all())


def test_six_landmarks_of_40_are_fine(api, w):
    six = ["x" * 40] + [f"Mark {i}" for i in range(5)]
    assert put(api, w.token_b, w.house_b, "landmarks", {"landmarks": six}).status_code == 200


@pytest.mark.parametrize(
    "body",
    [
        {"landmarks": ["a", "b", "c", "d", "e", "f", "g"]}, {"landmarks": ["x" * 41]},
        {"landmarks": ["Blue gate", "BLUE GATE"]}, {"landmarks": ["Blue gate", " blue gate "]},
        {"landmarks": [""]}, {"landmarks": ["  "]}, {"landmarks": [None]}, {"landmarks": "Blue gate"},
        {"landmarks": None}, {},
    ],
)
def test_landmark_rules(api, w, body):
    r = put(api, w.token_b, w.house_b, "landmarks", body)
    assert r.status_code == 422 and r.json() == {"error": "invalid_request", "fields": ["landmarks"]}
    assert api.scalar("SELECT landmarks FROM houses WHERE id = :h", h=w.house_b) == ["Blue gate"]


def test_landmarks_unknown_key(api, w):
    r = put(api, w.token_b, w.house_b, "landmarks", {"landmarks": [], "note": "x"})
    assert r.json()["fields"] == ["unknown_field"]


# --- choices --------------------------------------------------------------------

def _choices(api, house_id):
    return api.sql(
        "SELECT delivery_consent, delivery_consent_changed_at, calls_allowed, calls_allowed_changed_at "
        "FROM houses WHERE id = :h", h=house_id
    ).one()


def test_changed_at_moves_only_when_the_value_changes(api, w):
    start = _choices(api, w.house_b)
    assert start == (False, None, False, None)
    api.clock.advance(minutes=1)
    r = put(api, w.token_b, w.house_b, "choices", {"delivery_consent": True, "calls_allowed": False})
    assert r.status_code == 200
    assert r.json()["delivery_consent"] is True and r.json()["calls_allowed"] is False
    first = api.clock.now
    assert _choices(api, w.house_b) == (True, first, False, None)

    api.clock.advance(minutes=1)
    put(api, w.token_b, w.house_b, "choices", {"delivery_consent": True})  # same value
    assert _choices(api, w.house_b) == (True, first, False, None)

    api.clock.advance(minutes=1)
    put(api, w.token_b, w.house_b, "choices", {"calls_allowed": True})
    assert _choices(api, w.house_b) == (True, first, True, api.clock.now)

    api.clock.advance(minutes=1)
    put(api, w.token_b, w.house_b, "choices", {"delivery_consent": False})  # withdraw
    assert _choices(api, w.house_b)[:2] == (False, api.clock.now)


def test_choice_logs_hold_only_the_value(api, w):
    put(api, w.token_b, w.house_b, "choices", {"delivery_consent": True, "calls_allowed": True})
    put(api, w.token_b, w.house_b, "choices", {"calls_allowed": True})  # no change, no log
    put(api, w.token_b, w.house_b, "choices", {"calls_allowed": False})
    assert logs(api, "delivery_consent_changed") == [(w.b, w.house_b, {"value": True})]
    assert logs(api, "calls_allowed_changed") == [(w.b, w.house_b, {"value": True}),
                                                  (w.b, w.house_b, {"value": False})]


def test_choices_do_not_reset_verification(api, w):
    r = put(api, w.token_b, w.house_b, "choices", {"calls_allowed": True})
    assert r.json()["verification_status"] == "verified"


@pytest.mark.parametrize(
    "body,fields",
    [
        ({}, ["choices"]), ({"delivery_consent": "yes"}, ["delivery_consent"]),
        ({"calls_allowed": 1}, ["calls_allowed"]), ({"calls_allowed": None}, ["calls_allowed"]),
        ({"calls_allowed": True, "phone": "x"}, ["unknown_field"]),
    ],
)
def test_choice_rules(api, w, body, fields):
    r = put(api, w.token_b, w.house_b, "choices", body)
    assert r.status_code == 422 and r.json() == {"error": "invalid_request", "fields": fields}
    assert _choices(api, w.house_b) == (False, None, False, None)


@pytest.mark.parametrize("what,body", [("landmarks", {"landmarks": ["x"]}),
                                       ("choices", {"calls_allowed": True})])
def test_members_get_owner_only_and_strangers_404(api, w, what, body):
    for token in (w.token_only, w.token_entr):
        r = put(api, token, w.house_b, what, body)
        assert r.status_code == 403 and r.json() == {"error": "owner_only"}
    r = put(api, w.token_a, w.house_b, what, body)
    assert r.status_code == 404 and r.json() == {"error": "not_found"}
    assert _choices(api, w.house_b) == (False, None, False, None)
    assert api.scalar("SELECT landmarks FROM houses WHERE id = :h", h=w.house_b) == ["Blue gate"]
