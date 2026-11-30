"""B4 item 7: navigation, call request (with its limit) and the saved match."""

import datetime as dt
import logging

import pytest

from tests.deliverydata import add_parcel, make_dworld

ENDED = {"error": "access_ended"}
LABEL = "LABEL TEXT Asha Menon House A 676121 SECRET-LABEL"


@pytest.fixture
def d(api):
    w = make_dworld(api)
    w.log_start = api.scalar("SELECT coalesce(max(id), 0) FROM access_log")
    return w


def logs(api, d, action):
    return api.sql("SELECT actor_user_id, actor_role::text, house_id, parcel_id, details, at FROM access_log "
                   "WHERE id > :s AND action = :a ORDER BY id", s=d.log_start, a=action).all()


def post(api, d, what, parcel=None, **kw):
    return api.request("POST", f"/delivery/parcels/{parcel or d.mine}/{what}", d.token, **kw)


def set_house(api, d, consent=None, calls=None):
    if consent is not None:
        api.sql("UPDATE houses SET delivery_consent = :v WHERE id = :h", v=consent, h=d.house_a)
    if calls is not None:
        api.sql("UPDATE houses SET calls_allowed = :v WHERE id = :h", v=calls, h=d.house_a)


# --- navigation -----------------------------------------------------------------

def test_navigation_with_consent_is_204_and_logged(api, d):
    r = post(api, d, "navigation")
    assert r.status_code == 204 and r.content == b""
    ((actor, role, house, parcel, details, at),) = logs(api, d, "navigation_started")
    assert (actor, role, house, parcel, details) == (d.partner, "delivery_partner", d.house_a, d.mine, {})
    assert at == api.clock.now


def test_navigation_without_consent_is_refused_and_not_logged(api, d):
    set_house(api, d, consent=False)
    r = post(api, d, "navigation")
    assert r.status_code == 403 and r.json() == {"error": "no_consent"}
    assert logs(api, d, "navigation_started") == []


def test_consent_withdrawn_during_the_day_stops_navigation(api, d):
    assert post(api, d, "navigation").status_code == 204
    set_house(api, d, consent=False)
    assert post(api, d, "navigation").status_code == 403


# --- call request -------------------------------------------------------------

def test_call_is_logged_and_not_connected(api, d):
    r = post(api, d, "call")
    assert r.status_code == 202 and r.json() == {"connected": False, "reason": "calls_not_set_up"}
    ((actor, role, house, parcel, details, _),) = logs(api, d, "call_requested")
    assert (actor, role, house, parcel, details) == (d.partner, "delivery_partner", d.house_a, d.mine, {})


def test_calls_not_allowed_is_refused_and_not_logged(api, d):
    set_house(api, d, calls=False)
    r = post(api, d, "call")
    assert r.status_code == 403 and r.json() == {"error": "calls_not_allowed"}
    assert logs(api, d, "call_requested") == []


def test_at_most_3_calls_per_parcel_in_10_minutes(api, d):
    for _ in range(3):
        assert post(api, d, "call").status_code == 202
    r = post(api, d, "call")
    assert r.status_code == 429 and r.json() == {"error": "too_many_tries", "retry_after": 600}
    assert len(logs(api, d, "call_requested")) == 3  # the refused one is not logged
    api.clock.advance(minutes=9, seconds=59)
    assert post(api, d, "call").json()["retry_after"] == 1
    api.clock.advance(seconds=1)
    assert post(api, d, "call").status_code == 202


def test_the_window_slides(api, d):
    for _ in range(3):
        assert post(api, d, "call").status_code == 202
        api.clock.advance(minutes=2)
    # calls at 0, 2, 4 min; now 6 min: the first leaves the window at 10 min
    assert post(api, d, "call").json() == {"error": "too_many_tries", "retry_after": 240}
    api.clock.advance(minutes=4)
    assert post(api, d, "call").status_code == 202
    assert post(api, d, "call").json()["retry_after"] == 120  # the 2-min call leaves at 12 min


def test_the_limit_is_per_parcel(api, d):
    second = add_parcel(api, d.house_a, d.partner, d.today, "Second Parcel")
    for _ in range(3):
        post(api, d, "call")
    assert post(api, d, "call").status_code == 429
    assert post(api, d, "call", parcel=second).status_code == 202


# --- saved match --------------------------------------------------------------

def checked_at(api, d):
    return api.scalar("SELECT label_checked_at FROM parcels WHERE id = :p", p=d.mine)


@pytest.mark.parametrize("kw", [{}, {"json": {}}, {"content": b"   "}])
def test_label_checked_sets_the_time_once(api, d, kw):
    r = post(api, d, "label-checked", **kw)
    assert r.status_code == 204 and checked_at(api, d) == api.clock.now
    first = api.clock.now
    api.clock.advance(minutes=5)
    assert post(api, d, "label-checked").status_code == 204
    assert checked_at(api, d) == first  # a repeat changes nothing


def test_today_shows_label_checked(api, d):
    post(api, d, "label-checked")
    first = api.post("/delivery/today", None, d.token).json()["parcels"][0]
    assert first["parcel_id"] == str(d.mine) and first["label_checked"] is True


@pytest.mark.parametrize("kw", [
    {"json": {"label": LABEL}},
    {"json": LABEL},
    {"json": [LABEL]},
    {"content": LABEL.encode(), "headers": {"Content-Type": "text/plain"}},
    {"content": b"{}" + b" " * 70},  # over the 64-byte read limit
    {"content": ("x" * 5000 + LABEL).encode()},
])
def test_any_label_text_is_refused_and_kept_nowhere(api, d, kw, caplog):
    caplog.set_level(logging.DEBUG)
    r = post(api, d, "label-checked", **kw)
    assert r.status_code == 422 and r.json() == {"error": "invalid_request"}
    assert checked_at(api, d) is None
    assert "SECRET-LABEL" not in caplog.text and "SECRET-LABEL" not in r.text
    assert api.scalar("SELECT count(*) FROM access_log WHERE details::text LIKE '%SECRET%'") == 0
    assert api.scalar("SELECT count(*) FROM parcels WHERE row_to_json(parcels)::text LIKE '%SECRET%'") == 0
    assert api.scalar("SELECT count(*) FROM access_log WHERE id > :s", s=d.log_start) == 0


# --- ended ----------------------------------------------------------------------

@pytest.mark.parametrize("what", ["navigation", "call", "label-checked"])
def test_ended_parcel_is_410(api, d, what):
    r = post(api, d, what, parcel=d.done)
    assert r.status_code == 410 and r.json() == ENDED
    assert api.scalar("SELECT count(*) FROM access_log WHERE id > :s", s=d.log_start) == 0


@pytest.mark.parametrize("what", ["navigation", "call", "label-checked"])
def test_access_ends_when_the_parcel_closes(api, d, what):
    api.sql("UPDATE parcels SET status = 'delivered', handed_to = 'resident', completed_at = :t, "
            "access_ends_at = :t WHERE id = :p", t=api.clock.now - dt.timedelta(seconds=1), p=d.mine)
    assert post(api, d, what).status_code == 410
