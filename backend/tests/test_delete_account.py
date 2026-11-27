"""Item 7: DELETE /api/v1/me removes the account and its data."""

import pytest

from tests.authdata import GOOD_PASSWORD, make_user, otp_flow, phone

NAME, HOUSE, ROAD, LANDMARK, MEMBER = (
    "Zyxwv Resident", "Qwerty Villa", "Asdfgh Road", "Plumtree Corner", "Mnbvc Member",
)


def login(api, n):
    r = api.post("/auth/login", {"phone": phone(n), "password": GOOD_PASSWORD})
    assert r.status_code == 200
    return r.json()["token"]


def delete(api, token, password=GOOD_PASSWORD):
    return api.delete("/me", {"password": password}, token=token)


def _house(api, owner, code, name=HOUSE, road=ROAD, landmark=LANDMARK, point="POINT(0.0123 -0.0456)"):
    return api.scalar(
        "INSERT INTO houses (house_code, owner_user_id, house_name, road, area, pin_code, entrance_point, landmarks) "
        "VALUES (:c, :o, :n, :r, 'Demo Area', '676121', ST_GeogFromText(:pt), ARRAY[:l]) RETURNING id",
        c=code, o=owner, n=name, r=road, l=landmark, pt="SRID=4326;" + point,
    )


def _parcel(api, house, partner_row):
    return api.scalar(
        "INSERT INTO parcels (house_id, assigned_partner_id, delivery_date, recipient_name) "
        "VALUES (:h, :p, DATE '2026-11-27', :n) RETURNING id",
        h=house, p=partner_row, n=NAME,
    )


def _partner_row(api, user_id):
    return api.scalar("SELECT id FROM delivery_partners WHERE user_id = :u", u=user_id)


def _everything_as_text(api) -> str:
    tables = [r[0] for r in api.sql(
        "SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'spatial_ref_sys'"
    )]
    return "\n".join(
        str(r[0]) for t in tables for r in api.sql(f"SELECT row_to_json(x)::text FROM {t} x")
    )


@pytest.fixture
def world(api):
    """A resident with a house, a household member, a parcel and log rows; plus a
    neighbour's house where the resident is also a member."""
    resident = make_user(api, 1, name=NAME)
    partner = make_user(api, 2, role="delivery_partner", name="Demo Partner")
    neighbour = make_user(api, 3, name="Demo Neighbour")
    house = _house(api, resident, "GP-DEL-AAA-111")
    other_house = _house(api, neighbour, "GP-DEL-BBB-111", name="Neighbour House", road="Other Road",
                         landmark="Other Landmark", point="POINT(0.0987 -0.0654)")
    api.sql(
        "INSERT INTO household_members (house_id, user_id, name, relationship, access_level, phone_last4) "
        "VALUES (:h, :u, :n, 'owner', 'full', '0001'), (:h, NULL, :m, 'spouse', 'id_only', '0002'), "
        "(:o, :u, :n, 'tenant', 'id_only', '0001')",
        h=house, u=resident, n=NAME, m=MEMBER, o=other_house,
    )
    parcel = _parcel(api, house, _partner_row(api, partner))
    log_id = api.scalar(
        "INSERT INTO access_log (at, actor_user_id, actor_role, action, house_id, parcel_id) "
        "VALUES (TIMESTAMPTZ '2026-11-27 09:00+00', :p, 'delivery_partner', 'view_entrance', :h, :x) RETURNING id",
        p=partner, h=house, x=parcel,
    )
    point = api.scalar("SELECT entrance_point::text FROM houses WHERE id = :h", h=house)
    return {"resident": resident, "partner": partner, "house": house, "other_house": other_house,
            "parcel": parcel, "log_id": log_id, "point": point}


def test_delete_resident_removes_all_their_data(api, world):
    token = login(api, 1)
    api.post("/auth/otp/request", {"phone": phone(1), "purpose": "reset"})  # leaves an otp_codes row
    before_log = api.sql("SELECT at, action FROM access_log WHERE id = :i", i=world["log_id"]).one()

    r = delete(api, token)
    assert r.status_code == 204 and r.content == b""

    dump = _everything_as_text(api)
    for secret in (phone(1), "99900000001", NAME, HOUSE, ROAD, LANDMARK, MEMBER, world["point"]):
        assert secret not in dump
    assert api.scalar("SELECT count(*) FROM parcels WHERE id = :p", p=world["parcel"]) == 0
    assert api.scalar("SELECT count(*) FROM household_members WHERE house_id = :h",
                      h=world["other_house"]) == 0
    assert api.scalar("SELECT count(*) FROM houses WHERE id = :h", h=world["other_house"]) == 1
    row = api.sql("SELECT status::text, phone_e164, password_hash, display_name FROM users WHERE id = :u",
                  u=world["resident"]).one()
    assert tuple(row) == ("deleted", None, None, None)
    for table in ("sessions", "auth_tickets"):
        assert api.scalar(f"SELECT count(*) FROM {table} WHERE user_id = :u", u=world["resident"]) == 0
    assert api.scalar("SELECT count(*) FROM otp_codes") == 0

    # the log row stays, unchanged, with its links gone
    log = api.sql("SELECT at, action, actor_user_id, house_id, parcel_id FROM access_log WHERE id = :i",
                  i=world["log_id"]).one()
    assert (log.at, log.action) == tuple(before_log)
    assert log.house_id is None and log.parcel_id is None
    assert log.actor_user_id == world["partner"]  # someone else's action: still theirs

    last = api.sql("SELECT action, actor_user_id, actor_role::text FROM access_log ORDER BY id DESC LIMIT 1").one()
    assert tuple(last) == ("account_deleted", None, "resident")
    assert api.scalar("SELECT count(*) FROM access_log WHERE actor_user_id = :u", u=world["resident"]) == 0


def test_old_token_stops_working(api, world):
    token = login(api, 1)
    delete(api, token)
    assert api.get("/me", token=token).json() == {"error": "not_signed_in"}


def test_number_can_sign_up_again_as_a_new_account(api, world):
    delete(api, login(api, 1))
    t = otp_flow(api, 1, "signup").json()["ticket"]
    r = api.post("/auth/signup", {"ticket": t, "name": "Demo Again", "password": GOOD_PASSWORD})
    assert r.status_code == 200
    new_id = api.get("/me", token=r.json()["token"]).json()["id"]
    assert new_id != str(world["resident"])


def test_delete_partner_keeps_parcels(api, world):
    token = login(api, 2)
    assert delete(api, token).status_code == 204
    assert api.scalar("SELECT count(*) FROM parcels WHERE id = :p", p=world["parcel"]) == 1
    assert api.scalar("SELECT status::text FROM delivery_partners WHERE user_id = :u",
                      u=world["partner"]) == "blocked"
    row = api.sql("SELECT status::text, phone_e164, display_name FROM users WHERE id = :u",
                  u=world["partner"]).one()
    assert tuple(row) == ("deleted", None, None)
    assert "Demo Partner" not in _everything_as_text(api)
    assert api.post("/auth/login", {"phone": phone(2), "password": GOOD_PASSWORD}).status_code == 401
    # the partner's own earlier log row no longer points at them
    assert api.scalar("SELECT actor_user_id FROM access_log WHERE id = :i", i=world["log_id"]) is None


def test_wrong_password_changes_nothing(api, world):
    token = login(api, 1)
    r = delete(api, token, password="wrong9password")
    assert (r.status_code, r.json()) == (400, {"error": "wrong_current_password"})
    assert api.scalar("SELECT status::text FROM users WHERE id = :u", u=world["resident"]) == "active"
    assert api.scalar("SELECT count(*) FROM houses WHERE id = :h", h=world["house"]) == 1
    assert api.get("/me", token=token).status_code == 200


def test_admin_cannot_delete_themselves_here(api):
    make_user(api, 9, role="admin")
    r = delete(api, login(api, 9))
    assert (r.status_code, r.json()) == (403, {"error": "wrong_role"})


def test_not_signed_in(api):
    assert api.delete("/me", {"password": GOOD_PASSWORD}).json() == {"error": "not_signed_in"}
