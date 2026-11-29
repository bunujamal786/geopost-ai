"""Migration 0001 on geopost_test: upgrade, downgrade, and every rule in the schema.

All data here is fake. Each test runs in a transaction that is rolled back.
"""

import json

import pytest
from sqlalchemy import inspect, text
from sqlalchemy.exc import DBAPIError, IntegrityError

from tests.conftest import HEAD, migrate

TABLES = {"users", "houses", "household_members", "delivery_partners", "parcels", "access_log"}
ENUMS = {
    "user_role", "user_status", "verification_status", "member_relationship",
    "member_access", "partner_status", "parcel_status", "parcel_handed_to",
}
FORBIDDEN_KEYS = ["lat", "lon", "lng", "latitude", "longitude", "phone"]

_counter = iter(range(100, 1000))


def _n() -> int:
    return next(_counter)


def add_user(conn, phone: str | None = None, role: str = "resident") -> str:
    phone = phone or f"+9199990{_n():05d}"
    return conn.execute(
        text("INSERT INTO users (phone_e164, display_name, role) VALUES (:p, 'Demo', :r) RETURNING id"),
        {"p": phone, "r": role},
    ).scalar_one()


def add_house(conn, owner: str, code: str | None = None, qr: str | None = None,
              pin: str | None = "673001", road: str | None = "Demo Road",
              area: str | None = "Demo Area", name: str | None = "Demo House") -> str:
    code = code or f"GP-{_n():03d}-AAA-111"
    params = {"code": code, "owner": owner, "pin": pin, "road": road, "area": area, "name": name}
    cols, vals = "", ""
    if qr is not None:
        cols, vals = ", qr_token", ", :qr"
        params["qr"] = qr
    return conn.execute(
        text(
            f"INSERT INTO houses (house_code, owner_user_id, house_name, road, area, pin_code, "
            f"entrance_point{cols}) VALUES (:code, :owner, :name, :road, :area, :pin, "
            f"ST_GeogFromText('SRID=4326;POINT(0 0)'){vals}) RETURNING id"
        ),
        params,
    ).scalar_one()


def add_partner(conn, user_id: str) -> str:
    return conn.execute(
        text("INSERT INTO delivery_partners (user_id, hub_name) VALUES (:u, 'Demo Hub') RETURNING id"),
        {"u": user_id},
    ).scalar_one()


def add_log(conn, details: dict | None = None, action: str = "view_entrance") -> int:
    return conn.execute(
        text("INSERT INTO access_log (action, details) VALUES (:a, CAST(:d AS jsonb)) RETURNING id"),
        {"a": action, "d": json.dumps(details or {})},
    ).scalar_one()


def fails(conn, fn, exc=DBAPIError) -> None:
    """Assert fn(conn) fails, keeping the outer test transaction usable."""
    sp = conn.begin_nested()
    with pytest.raises(exc):
        fn()
    sp.rollback()


# --- upgrade / downgrade -------------------------------------------------

def _tables(conn) -> set[str]:
    return set(inspect(conn).get_table_names()) & TABLES


def _enums(conn) -> set[str]:
    rows = conn.execute(text("SELECT typname FROM pg_type WHERE typtype = 'e'")).scalars()
    return set(rows) & ENUMS


def test_upgrade_and_downgrade(migrated_engine):
    try:
        migrate(migrated_engine, "base")
        with migrated_engine.connect() as c:
            assert _tables(c) == set()
            assert _enums(c) == set()
        migrate(migrated_engine, "head")
        with migrated_engine.connect() as c:
            assert _tables(c) == TABLES
            assert _enums(c) == ENUMS
            assert c.execute(text("SELECT version_num FROM alembic_version")).scalar_one() == HEAD
            # downgrade keeps the extensions (they belong to the DB set-up)
            exts = set(c.execute(text("SELECT extname FROM pg_extension")).scalars())
            assert {"postgis", "pgcrypto"} <= exts
    finally:
        migrate(migrated_engine, "head")


def test_entrance_point_is_geography_with_gist_index(conn):
    col = conn.execute(text(
        "SELECT type FROM geography_columns WHERE f_table_name = 'houses' AND f_geography_column = 'entrance_point'"
    )).scalar_one()
    assert col.lower() == "point"
    idx = conn.execute(text(
        "SELECT indexdef FROM pg_indexes WHERE indexname = 'houses_entrance_point_gist'"
    )).scalar_one()
    assert "USING gist" in idx


def test_partner_date_index_exists(conn):
    idx = conn.execute(text(
        "SELECT indexdef FROM pg_indexes WHERE indexname = 'parcels_partner_date_idx'"
    )).scalar_one()
    assert "(assigned_partner_id, delivery_date)" in idx


# --- unique values ---------------------------------------------------------

def test_phone_is_unique(conn):
    add_user(conn, phone="+919999900001")
    fails(conn, lambda: add_user(conn, phone="+919999900001"), IntegrityError)


def test_house_code_is_unique(conn):
    owner = add_user(conn)
    add_house(conn, owner, code="GP-AAA-BBB-111")
    fails(conn, lambda: add_house(conn, owner, code="GP-AAA-BBB-111"), IntegrityError)


def test_qr_token_is_unique_and_random_by_default(conn):
    owner = add_user(conn)
    token = "f" * 48
    add_house(conn, owner, code="GP-QRA-AAA-111", qr=token)
    fails(conn, lambda: add_house(conn, owner, code="GP-QRB-AAA-111", qr=token), IntegrityError)
    a = add_house(conn, owner, code="GP-QRC-AAA-111")
    b = add_house(conn, owner, code="GP-QRD-AAA-111")
    tokens = conn.execute(
        text("SELECT qr_token FROM houses WHERE id IN (:a, :b)"), {"a": a, "b": b}
    ).scalars().all()
    assert len(set(tokens)) == 2 and all(len(t) == 48 for t in tokens)


def test_one_delivery_partner_row_per_user(conn):
    user = add_user(conn, role="delivery_partner")
    add_partner(conn, user)
    fails(conn, lambda: add_partner(conn, user), IntegrityError)


# --- CHECKs ----------------------------------------------------------------

@pytest.mark.parametrize("bad", ["67300", "6730011", "67300A", " 673001"])
def test_pin_code_must_be_6_digits(conn, bad):
    owner = add_user(conn)
    fails(conn, lambda: add_house(conn, owner, code="GP-PIN-AAA-111", pin=bad), IntegrityError)
    add_house(conn, owner, code="GP-PIN-BBB-111", pin="673001")


@pytest.mark.parametrize("field", ["house_name", "road", "area", "pin_code"])
@pytest.mark.parametrize("value", [None, "", "   "])
def test_house_name_road_area_pin_are_required(conn, field, value):
    owner = add_user(conn)
    arg = {"house_name": "name", "pin_code": "pin"}.get(field, field)
    fails(conn, lambda: add_house(conn, owner, code="GP-REQ-AAA-111", **{arg: value}), IntegrityError)
    add_house(conn, owner, code="GP-REQ-BBB-111")


def test_house_address_columns_are_not_null(conn):
    nullable = set(conn.execute(text(
        "SELECT column_name FROM information_schema.columns "
        "WHERE table_name = 'houses' AND is_nullable = 'YES'"
    )).scalars())
    assert nullable & {"house_name", "road", "area", "pin_code", "entrance_point"} == set()


@pytest.mark.parametrize("bad", ["GP-AAA-BBB", "gp-aaa-bbb-111", "XX-AAA-BBB-111", "GP-AAAA-BB-111"])
def test_house_code_format(conn, bad):
    owner = add_user(conn)
    fails(conn, lambda: add_house(conn, owner, code=bad), IntegrityError)


@pytest.mark.parametrize("bad", ["123", "12345", "12a4", "+919999900001"])
def test_phone_last4_must_be_exactly_4_digits(conn, bad):
    owner = add_user(conn)
    house = add_house(conn, owner, code="GP-MEM-AAA-111")
    sql = text(
        "INSERT INTO household_members (house_id, name, relationship, phone_last4) "
        "VALUES (:h, 'Demo Member', 'spouse', :p)"
    )
    fails(conn, lambda: conn.execute(sql, {"h": house, "p": bad}), IntegrityError)
    conn.execute(sql, {"h": house, "p": "1234"})


def test_household_members_has_no_full_phone_column(conn):
    cols = {c["name"] for c in inspect(conn).get_columns("household_members")}
    assert {c for c in cols if "phone" in c or "mobile" in c} == {"phone_last4"}


def test_users_phone_must_be_e164(conn):
    fails(conn, lambda: add_user(conn, phone="9999900001"), IntegrityError)


# --- access_log --------------------------------------------------------------

def test_access_log_update_fails(conn):
    log_id = add_log(conn, {"source": "test"})
    fails(conn, lambda: conn.execute(
        text("UPDATE access_log SET action = 'changed' WHERE id = :i"), {"i": log_id}
    ))


def test_access_log_delete_fails(conn):
    log_id = add_log(conn, {"source": "test"})
    fails(conn, lambda: conn.execute(text("DELETE FROM access_log WHERE id = :i"), {"i": log_id}))


def test_access_log_truncate_fails(conn):
    add_log(conn)
    fails(conn, lambda: conn.execute(text("TRUNCATE access_log")))


@pytest.mark.parametrize("key", FORBIDDEN_KEYS + ["LAT", "Phone", "phone_e164", "phone_number"])
def test_access_log_details_reject_location_and_phone_keys(conn, key):
    fails(conn, lambda: add_log(conn, {key: "x"}), IntegrityError)


@pytest.mark.parametrize("details", [
    {"route": {"lat": 1}},
    {"points": [{"x": 1}, {"longitude": 2}]},
    {"a": {"b": {"phone": "x"}}},
])
def test_access_log_details_reject_nested_keys(conn, details):
    fails(conn, lambda: add_log(conn, details), IntegrityError)


def test_access_log_accepts_safe_details(conn):
    add_log(conn, {"phone_last4": "1234", "source": "app", "items": [{"n": 1}]})


def test_access_log_details_must_be_an_object(conn):
    fails(conn, lambda: conn.execute(
        text("INSERT INTO access_log (action, details) VALUES ('x', '[1]'::jsonb)")
    ), IntegrityError)


# --- defaults and updated_at -------------------------------------------------

def test_house_defaults(conn):
    owner = add_user(conn)
    house = add_house(conn, owner, code="GP-DEF-AAA-111")
    row = conn.execute(text(
        "SELECT verification_status, delivery_consent, calls_allowed, landmarks "
        "FROM houses WHERE id = :h"
    ), {"h": house}).one()
    assert row == ("pending", False, False, [])


def test_updated_at_is_set_by_trigger(conn):
    user = add_user(conn)
    conn.execute(
        text("UPDATE users SET display_name = 'Demo 2', updated_at = '2000-01-01' WHERE id = :u"),
        {"u": user},
    )
    year = conn.execute(
        text("SELECT extract(year FROM updated_at) FROM users WHERE id = :u"), {"u": user}
    ).scalar_one()
    assert year > 2000
