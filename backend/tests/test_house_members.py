"""B3 item 6: household members. Full numbers come in, only 4 digits stay."""

import logging

import pytest

from tests.authdata import phone
from tests.housedata import add_member, make_world

FULL = phone(73519)  # +99900073519: the full number must never be stored or logged
FULL_DIGITS = FULL[1:]


@pytest.fixture
def w(api):
    return make_world(api)


def members(api, token, house_id):
    r = api.get(f"/houses/{house_id}/members", token=token)
    assert r.status_code == 200, r.text
    return r.json()["members"]


def add(api, token, house_id, **body):
    body = {"name": "Kid One", "relationship": "child", "access": "id_only", **body}
    return api.request("POST", f"/houses/{house_id}/members", token, json=body)


def change(api, token, house_id, member_id, body):
    return api.request("PATCH", f"/houses/{house_id}/members/{member_id}", token, json=body)


def remove(api, token, house_id, member_id):
    return api.request("DELETE", f"/houses/{house_id}/members/{member_id}", token)


def everything_as_text(api) -> str:
    tables = [r[0] for r in api.sql(
        "SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'spatial_ref_sys'"
    )]
    return "\n".join(str(r[0]) for t in tables for r in api.sql(f"SELECT row_to_json(x)::text FROM {t} x"))


# --- list -------------------------------------------------------------------

def test_owner_sees_everyone_with_status(api, w):
    add(api, w.token_b, w.house_b, name="Invited Spouse", relationship="spouse", mobile=FULL)
    rows = members(api, w.token_b, w.house_b)
    assert rows[0]["is_owner"] is True and rows[0]["relationship"] == "owner"
    assert rows[0]["access"] == "full" and rows[0]["status"] == "active"
    by_name = {r["name"]: r for r in rows}
    assert by_name["Invited Spouse"]["status"] == "invited"
    assert by_name["Invited Spouse"]["phone_last4"] == FULL[-4:]
    assert by_name["Linked Only"]["status"] == "active"
    assert set(rows[0]) == {"id", "name", "relationship", "access", "phone_last4", "status", "is_owner"}


def test_child_without_a_number_is_active(api, w):
    add(api, w.token_b, w.house_b)
    kid = next(r for r in members(api, w.token_b, w.house_b) if r["name"] == "Kid One")
    assert kid["status"] == "active" and kid["phone_last4"] is None


def test_id_and_entrance_member_sees_the_list_with_digits(api, w):
    rows = members(api, w.token_entr, w.house_b)
    assert len(rows) == 3 and all("phone_last4" in r for r in rows)


def test_id_only_member_sees_names_and_relationships_only(api, w):
    r = api.get(f"/houses/{w.house_b}/members", token=w.token_only)
    assert all(set(m) == {"name", "relationship"} for m in r.json()["members"])
    for n in (2, 3, 4):
        assert phone(n)[-4:] not in r.text


def test_old_full_member_row_is_shown_as_id_and_entrance(api, w):
    add_member(api, w.house_b, None, "full", name="Old Full Row")
    row = next(r for r in members(api, w.token_b, w.house_b) if r["name"] == "Old Full Row")
    assert row["access"] == "id_and_entrance"


# --- add ----------------------------------------------------------------------

def test_full_number_is_never_stored_or_logged(api, w, caplog):
    caplog.set_level(logging.DEBUG)
    r = add(api, w.token_b, w.house_b, name="Invited Spouse", relationship="spouse",
            access="id_and_entrance", mobile=FULL)
    assert r.status_code == 201, r.text
    body = r.json()
    assert body["phone_last4"] == FULL[-4:] and body["status"] == "invited"
    assert FULL_DIGITS not in r.text
    stored = everything_as_text(api)
    assert FULL_DIGITS not in stored and FULL_DIGITS[-8:] not in stored
    assert FULL_DIGITS not in caplog.text and FULL[-4:] not in caplog.text


def test_add_logs_no_name_and_no_digits(api, w):
    r = add(api, w.token_b, w.house_b, name="Zqxj Person", mobile=FULL)
    details = api.scalar(
        "SELECT details FROM access_log WHERE action = 'member_added' AND house_id = :h", h=w.house_b
    )
    assert details == {"member_id": r.json()["id"]}


@pytest.mark.parametrize(
    "body,fields",
    [
        ({"name": ""}, ["name"]), ({"name": "x" * 61}, ["name"]), ({"name": None}, ["name"]),
        ({"relationship": "owner"}, ["relationship"]), ({"relationship": "cousin"}, ["relationship"]),
        ({"access": "everything"}, ["access"]),
        ({"mobile": "12345"}, ["mobile"]), ({"mobile": "+91512345678"}, ["mobile"]),
        ({"mobile": 919876543210}, ["mobile"]), ({"surprise": 1}, ["unknown_field"]),
    ],
)
def test_add_rules(api, w, body, fields):
    r = add(api, w.token_b, w.house_b, **body)
    assert r.status_code == 422 and r.json() == {"error": "invalid_request", "fields": fields}
    assert len(members(api, w.token_b, w.house_b)) == 3


def test_bad_number_is_not_echoed(api, w):
    r = add(api, w.token_b, w.house_b, mobile="+9100012345")
    assert r.status_code == 422 and "12345" not in r.text


def test_full_access_is_refused(api, w):
    r = add(api, w.token_b, w.house_b, access="full")
    assert r.status_code == 422 and r.json() == {"error": "invalid_access"}


@pytest.mark.parametrize("field", ["name", "relationship", "access"])
def test_add_needs_name_relationship_and_access(api, w, field):
    body = {"name": "Kid", "relationship": "child", "access": "id_only"}
    del body[field]
    r = api.request("POST", f"/houses/{w.house_b}/members", w.token_b, json=body)
    assert r.status_code == 422 and r.json()["fields"] == [field]


def test_eleventh_member_is_refused(api, w):
    # House B has the owner and 2 members: 7 more make 10.
    for i in range(7):
        assert add(api, w.token_b, w.house_b, name=f"Member {i}").status_code == 201
    r = add(api, w.token_b, w.house_b, name="One Too Many")
    assert r.status_code == 409 and r.json() == {"error": "too_many_members"}
    assert len(members(api, w.token_b, w.house_b)) == 10


# --- change and remove ----------------------------------------------------------

def test_change_a_member(api, w):
    kid = add(api, w.token_b, w.house_b).json()
    r = change(api, w.token_b, w.house_b, kid["id"], {"name": "Kid Renamed", "access": "id_and_entrance",
                                                      "relationship": "other", "mobile": FULL})
    assert r.status_code == 200, r.text
    assert r.json() | {"id": None} == {"id": None, "name": "Kid Renamed", "relationship": "other",
                                       "access": "id_and_entrance", "phone_last4": FULL[-4:],
                                       "status": "invited", "is_owner": False}
    r = change(api, w.token_b, w.house_b, kid["id"], {"mobile": None})
    assert r.json()["phone_last4"] is None and r.json()["status"] == "active"
    assert FULL_DIGITS not in everything_as_text(api)
    details = api.sql("SELECT details FROM access_log WHERE action = 'member_changed' AND house_id = :h "
                      "ORDER BY id", h=w.house_b).scalars().all()
    assert details[0] == {"member_id": kid["id"], "fields": ["access", "mobile", "name", "relationship"]}


@pytest.mark.parametrize(
    "body,status,answer",
    [
        ({}, 422, {"error": "invalid_request"}),
        ({"access": "full"}, 422, {"error": "invalid_access"}),
        ({"relationship": "owner"}, 422, {"error": "invalid_request", "fields": ["relationship"]}),
        ({"mobile": "123"}, 422, {"error": "invalid_request", "fields": ["mobile"]}),
        ({"name": "   "}, 422, {"error": "invalid_request", "fields": ["name"]}),
        ({"name": None}, 422, {"error": "invalid_request", "fields": ["name"]}),
    ],
)
def test_change_rules(api, w, body, status, answer):
    kid = add(api, w.token_b, w.house_b).json()
    r = change(api, w.token_b, w.house_b, kid["id"], body)
    assert r.status_code == status and r.json() == answer


@pytest.mark.parametrize("body", [{"relationship": "spouse"}, {"access": "id_only"},
                                  {"relationship": "owner"}, {"mobile": FULL}])
def test_owner_row_relationship_access_and_number_are_fixed(api, w, body):
    r = change(api, w.token_b, w.house_b, w.b_owner_row, body)
    assert r.status_code == 409 and r.json() == {"error": "owner_row"}
    owner = members(api, w.token_b, w.house_b)[0]
    assert (owner["relationship"], owner["access"], owner["phone_last4"]) == ("owner", "full", phone(2)[-4:])


def test_owner_row_name_can_change(api, w):
    r = change(api, w.token_b, w.house_b, w.b_owner_row, {"name": "B Renamed"})
    assert r.status_code == 200 and r.json()["name"] == "B Renamed" and r.json()["is_owner"]


def test_owner_row_cannot_be_deleted(api, w):
    r = remove(api, w.token_b, w.house_b, w.b_owner_row)
    assert r.status_code == 409 and r.json() == {"error": "owner_row"}
    assert len(members(api, w.token_b, w.house_b)) == 3


def test_remove_a_member_ends_their_access(api, w):
    row = next(r for r in members(api, w.token_b, w.house_b) if r["name"] == "Linked Only")
    assert api.get(f"/houses/{w.house_b}", token=w.token_only).status_code == 200
    r = remove(api, w.token_b, w.house_b, row["id"])
    assert r.status_code == 204
    assert api.get(f"/houses/{w.house_b}", token=w.token_only).status_code == 404
    details = api.scalar("SELECT details FROM access_log WHERE action = 'member_removed' AND house_id = :h",
                         h=w.house_b)
    assert details == {"member_id": row["id"]}


def test_member_of_house_a_cannot_be_reached_through_house_b(api, w):
    a_kid = add(api, w.token_a, w.house_a).json()
    for r in (change(api, w.token_b, w.house_b, a_kid["id"], {"name": "Hijacked"}),
              remove(api, w.token_b, w.house_b, a_kid["id"])):
        assert r.status_code == 404 and r.json() == {"error": "not_found"}
    assert next(m for m in members(api, w.token_a, w.house_a) if m["id"] == a_kid["id"])["name"] == "Kid One"


@pytest.mark.parametrize("member_id", ["not-a-uuid", "00000000-0000-0000-0000-000000000000"])
def test_unknown_member_is_404(api, w, member_id):
    for r in (change(api, w.token_b, w.house_b, member_id, {"name": "X"}),
              remove(api, w.token_b, w.house_b, member_id)):
        assert r.status_code == 404 and r.json() == {"error": "not_found"}
