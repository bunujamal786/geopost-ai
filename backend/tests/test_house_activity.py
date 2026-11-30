"""B4 item 9: the resident's access activity (house owner only)."""

import datetime as dt

import pytest

from app import db, manage
from app.auth import audit
from app.auth.passwords import hash_password
from tests.authdata import make_user, phone
from tests.deliverydata import OTHER_PARTNER, OWNER_A, OWNER_B, PARTNER, make_dworld
from tests.housedata import POINT_A, add_member, token_for
from tests.photodata import JPEG, PNG


@pytest.fixture
def d(api):
    return make_dworld(api)


def activity(api, d, token=None, house=None, days=None):
    q = f"?days={days}" if days is not None else ""
    return api.get(f"/houses/{house or d.house_a}/activity{q}", token or d.token_owner_a)


def partner_day(api, d):
    """Everything a partner does at house A, one minute apart."""
    owner_photo = api.request("PUT", f"/houses/{d.house_a}/photos/gate", d.token_owner_a, content=JPEG,
                              headers={"Content-Type": "image/jpeg"})
    assert owner_photo.status_code == 200
    base = f"/delivery/parcels/{d.mine}"
    steps = [
        lambda: api.get(base, d.token),
        lambda: api.get(base + "/photos/gate", d.token),
        lambda: api.post(base + "/navigation", None, d.token),
        lambda: api.post(base + "/call", None, d.token),
        lambda: api.request("PUT", base + "/proof", d.token, content=PNG, headers={"Content-Type": "image/png"}),
        lambda: api.post(base + "/complete", {"handed_to": "family_member"}, d.token),
    ]
    for step in steps:
        api.clock.advance(minutes=1)
        assert step().status_code < 300


def test_owner_sees_the_partners_views_and_the_delivery(api, d):
    partner_day(api, d)
    r = activity(api, d)
    assert r.status_code == 200, r.text
    items = r.json()["activity"]
    partner_items = [i for i in items if i["who"] != "You"]
    assert [i["kind"] for i in partner_items] == [
        "parcel_delivered", "call_requested", "navigation_started", "photo_viewed", "entrance_viewed"]
    assert all(i["who"] == "Ravi · Demo Hub" for i in partner_items)  # first name + hub
    assert all(i["parcel_id"] == str(d.mine) for i in partner_items)
    assert partner_items[0]["details"] == {"handed_to": "family_member"}
    assert partner_items[3]["details"] == {"kind": "gate"}
    assert partner_items[0]["at"] == api.clock.now.isoformat()
    ats = [i["at"] for i in items]
    assert ats == sorted(ats, reverse=True)  # newest first
    # the owner's own photo upload is there as "You"
    (mine,) = [i for i in items if i["who"] == "You"]
    assert mine["kind"] == "photo_added" and mine["details"] == {"kind": "gate"} and "parcel_id" not in mine


def test_problem_reason_is_shown(api, d):
    api.post(f"/delivery/parcels/{d.mine}/problem", {"reason": "nobody_answered"}, d.token)
    (item,) = activity(api, d).json()["activity"]
    assert item["kind"] == "parcel_problem" and item["details"] == {"reason": "nobody_answered"}


def test_owner_changes_are_you_and_the_console_is_pilot_team(api, d):
    api.request("PUT", f"/houses/{d.house_a}/choices", d.token_owner_a, json={"calls_allowed": False})
    api.clock.advance(minutes=1)
    with db.transaction() as conn:
        manage.run(conn, ["verify-house", "--code", "GP-AAA-AAA-AAA", "--status", "verified"], api.clock.now)
    items = activity(api, d).json()["activity"]
    assert [(i["kind"], i["who"], i["details"]) for i in items] == [
        ("house_verification_changed", "Pilot team", {"status": "verified"}),
        ("calls_allowed_changed", "You", {"value": False}),
    ]


def test_another_houses_events_never_appear(api, d):
    # the other partner works at house C; partner one views house A
    api.get(f"/delivery/parcels/{d.other}", d.token_other)
    api.get(f"/delivery/parcels/{d.mine}", d.token)
    api.request("PUT", f"/houses/{d.house_b}/choices", token_for(api, d.owner_b), json={"calls_allowed": True})
    items = activity(api, d).json()["activity"]
    assert [i["kind"] for i in items] == ["entrance_viewed"]
    assert "Other" not in str(items)
    b_items = activity(api, d, token_for(api, d.owner_b), d.house_b).json()["activity"]
    assert [i["kind"] for i in b_items] == ["calls_allowed_changed"]


def test_members_get_403_and_strangers_404(api, d):
    member = make_user(api, 41, password=None)
    add_member(api, d.house_a, member, "id_and_entrance")
    assert activity(api, d, token_for(api, member)).json() == {"error": "owner_only"}
    assert activity(api, d, token_for(api, d.owner_b)).json() == {"error": "not_found"}
    assert activity(api, d, d.token).json() == {"error": "wrong_role"}
    assert activity(api, d, d.token_admin).json() == {"error": "wrong_role"}


def test_a_deleted_partner_shows_as_delivery_partner(api, d):
    api.get(f"/delivery/parcels/{d.mine}", d.token)
    api.sql("UPDATE users SET password_hash = :h WHERE id = :u", h=hash_password("mango7tree"), u=d.partner)
    assert api.delete("/me", {"password": "mango7tree"}, d.token).status_code == 204
    (item,) = activity(api, d).json()["activity"]
    assert item["kind"] == "entrance_viewed" and item["who"] == "Delivery partner"
    assert "Ravi" not in str(item)


def test_never_a_phone_number_or_a_point(api, d):
    partner_day(api, d)
    text = activity(api, d).text
    for n in (PARTNER, OTHER_PARTNER, OWNER_A, OWNER_B):
        assert phone(n) not in text and phone(n)[-4:] not in text
    for value in POINT_A:
        assert str(abs(value))[2:] not in text
    for key in ('"lat"', '"lon"', "member_id", '"fields"'):
        assert key not in text


def test_unsafe_details_are_left_out(api, d):
    r = api.post(f"/houses/{d.house_a}/members", {"name": "Demo Spouse", "relationship": "spouse",
                                                  "access": "id_only"}, d.token_owner_a)
    assert r.status_code == 201, r.text
    (item,) = activity(api, d).json()["activity"]
    assert item["kind"] == "member_added" and item["details"] == {}  # member id and field names are not shown


def test_other_log_rows_are_not_activity(api, d):
    api.post("/delivery/today", None, d.token)  # today_list_viewed has no house
    api.request("PUT", f"/delivery/parcels/{d.mine}/proof", d.token, content=PNG,
                headers={"Content-Type": "image/png"})  # proof_photo_added: not listed
    with db.transaction() as conn:
        manage.run(conn, ["add-parcel", "--house", "GP-AAA-AAA-AAA", "--partner-phone", phone(PARTNER),
                          "--recipient", "Demo"], api.clock.now)  # parcel_assigned: not listed
    assert activity(api, d).json()["activity"] == []


def _old_event(api, d, days_ago: float):
    with api.engine.begin() as conn:
        audit.log(conn, "entrance_viewed", api.clock.now - dt.timedelta(days=days_ago), d.partner,
                  "delivery_partner", house_id=d.house_a, parcel_id=d.mine)


def test_days_window(api, d):
    _old_event(api, d, 31)
    _old_event(api, d, 2)
    assert len(activity(api, d).json()["activity"]) == 1          # default 30 days
    assert len(activity(api, d, days=90).json()["activity"]) == 2
    assert len(activity(api, d, days=1).json()["activity"]) == 0


@pytest.mark.parametrize("days", ["0", "91", "abc", "-5", "1.5", ""])
def test_days_must_be_1_to_90(api, d, days):
    r = activity(api, d, days=days)
    assert r.status_code == 422 and r.json() == {"error": "invalid_request", "fields": ["days"]}
