"""Migration 0002 on geopost_test: auth tables and account deletion support."""

import hashlib

import pytest
from sqlalchemy import inspect, text
from sqlalchemy.exc import DBAPIError, IntegrityError

from tests.conftest import HEAD, migrate, migrate_to
from tests.test_migrations import add_house, add_log, add_partner, add_user, fails

AUTH_TABLES = {"sessions", "otp_codes", "auth_tickets", "auth_attempts"}


def h(value: str) -> str:
    return hashlib.sha256(value.encode()).hexdigest()


def _tables(conn) -> set[str]:
    return set(inspect(conn).get_table_names())


def _status_values(conn) -> list[str]:
    return list(conn.execute(text("SELECT unnest(enum_range(NULL::user_status))::text")).scalars())


def test_upgrade_and_downgrade_0002(migrated_engine):
    try:
        migrate_to(migrated_engine, "0001")
        with migrated_engine.connect() as c:
            assert _tables(c) & AUTH_TABLES == set()
            assert _status_values(c) == ["active", "blocked"]
            assert c.execute(text("SELECT version_num FROM alembic_version")).scalar_one() == "0001"
        migrate(migrated_engine, "head")
        with migrated_engine.connect() as c:
            assert AUTH_TABLES <= _tables(c)
            assert _status_values(c) == ["active", "blocked", "deleted"]
            assert c.execute(text("SELECT version_num FROM alembic_version")).scalar_one() == HEAD
    finally:
        migrate(migrated_engine, "head")


def test_new_tables_have_no_phone_column(conn):
    # auth_tickets got phone_e164 in 0003 (rows live at most 10 minutes).
    for table in AUTH_TABLES - {"auth_tickets"}:
        cols = {c["name"] for c in inspect(conn).get_columns(table)}
        assert not {c for c in cols if "phone" in c and c != "phone_hash"}, table


def _session(conn, user, token_hash):
    conn.execute(
        text("INSERT INTO sessions (user_id, token_hash, expires_at) VALUES (:u, :t, now() + interval '1 day')"),
        {"u": user, "t": token_hash},
    )


def test_session_token_hash_is_unique(conn):
    user = add_user(conn)
    _session(conn, user, h("token-a"))
    fails(conn, lambda: _session(conn, user, h("token-a")), IntegrityError)


def test_session_token_hash_must_be_sha256_hex(conn):
    user = add_user(conn)
    fails(conn, lambda: _session(conn, user, "plain-token"), IntegrityError)


def _ticket(conn, ticket_hash):
    conn.execute(
        text(
            "INSERT INTO auth_tickets (phone_hash, phone_e164, purpose, ticket_hash, expires_at) "
            "VALUES (:p, '+99900000099', 'signup', :t, now() + interval '10 minutes')"
        ),
        {"p": h("+99900000099"), "t": ticket_hash},
    )


def test_ticket_hash_is_unique(conn):
    _ticket(conn, h("ticket-a"))
    fails(conn, lambda: _ticket(conn, h("ticket-a")), IntegrityError)


def test_sessions_go_when_user_row_is_deleted(conn):
    user = add_user(conn)
    _session(conn, user, h("token-b"))
    conn.execute(text("DELETE FROM users WHERE id = :u"), {"u": user})
    assert conn.execute(text("SELECT count(*) FROM sessions")).scalar_one() == 0


# --- deleted users -------------------------------------------------------------

def test_deleted_user_must_be_a_tombstone(conn):
    user = add_user(conn)
    # deleted but still holding the phone / name -> refused
    fails(conn, lambda: conn.execute(
        text("UPDATE users SET status = 'deleted' WHERE id = :u"), {"u": user}
    ), IntegrityError)
    fails(conn, lambda: conn.execute(
        text("UPDATE users SET status = 'deleted', phone_e164 = NULL WHERE id = :u"), {"u": user}
    ), IntegrityError)
    conn.execute(
        text(
            "UPDATE users SET status = 'deleted', phone_e164 = NULL, password_hash = NULL, "
            "display_name = NULL WHERE id = :u"
        ),
        {"u": user},
    )


def test_active_user_needs_a_phone(conn):
    user = add_user(conn)
    fails(conn, lambda: conn.execute(
        text("UPDATE users SET phone_e164 = NULL WHERE id = :u"), {"u": user}
    ), IntegrityError)


def test_tombstones_free_the_phone_number(conn):
    user = add_user(conn, phone="+99900000077")
    conn.execute(
        text(
            "UPDATE users SET status = 'deleted', phone_e164 = NULL, password_hash = NULL, "
            "display_name = NULL WHERE id = :u"
        ),
        {"u": user},
    )
    add_user(conn, phone="+99900000077")  # the number can sign up again
    add_user(conn, phone="+99900000078")


# --- access_log after 0002 -----------------------------------------------------

def _linked_log(conn):
    owner = add_user(conn)
    house = add_house(conn, owner, code="GP-LOG-AAA-111")
    partner = add_partner(conn, add_user(conn, role="delivery_partner"))
    parcel = conn.execute(
        text(
            "INSERT INTO parcels (house_id, assigned_partner_id, delivery_date, recipient_name) "
            "VALUES (:h, :p, current_date, 'Demo') RETURNING id"
        ),
        {"h": house, "p": partner},
    ).scalar_one()
    log_id = conn.execute(
        text(
            "INSERT INTO access_log (actor_user_id, actor_role, action, house_id, parcel_id, details) "
            "VALUES (:u, 'resident', 'view_entrance', :h, :p, '{\"source\": \"test\"}') RETURNING id"
        ),
        {"u": owner, "h": house, "p": parcel},
    ).scalar_one()
    return owner, house, parcel, log_id


def _log_row(conn, log_id):
    return conn.execute(
        text("SELECT at, actor_role, action, details, actor_user_id, house_id, parcel_id FROM access_log WHERE id = :i"),
        {"i": log_id},
    ).one()


def test_access_log_normal_update_still_fails(conn):
    log_id = add_log(conn, {"source": "test"})
    fails(conn, lambda: conn.execute(
        text("UPDATE access_log SET action = 'changed' WHERE id = :i"), {"i": log_id}
    ))


def test_access_log_update_nulling_a_link_and_changing_more_fails(conn):
    _, _, _, log_id = _linked_log(conn)
    fails(conn, lambda: conn.execute(
        text("UPDATE access_log SET house_id = NULL, action = 'changed' WHERE id = :i"), {"i": log_id}
    ))


def test_access_log_cannot_point_a_link_somewhere_else(conn):
    _, _, _, log_id = _linked_log(conn)
    other = add_house(conn, add_user(conn), code="GP-LOG-BBB-111")
    fails(conn, lambda: conn.execute(
        text("UPDATE access_log SET house_id = :o WHERE id = :i"), {"o": other, "i": log_id}
    ))


def test_access_log_delete_still_fails(conn):
    log_id = add_log(conn, {"source": "test"})
    fails(conn, lambda: conn.execute(text("DELETE FROM access_log WHERE id = :i"), {"i": log_id}))


def test_access_log_truncate_still_fails(conn):
    add_log(conn)
    fails(conn, lambda: conn.execute(text("TRUNCATE access_log")))


def test_deleting_house_nulls_log_links_and_keeps_the_row(conn):
    _, house, _parcel, log_id = _linked_log(conn)
    before = _log_row(conn, log_id)
    conn.execute(text("DELETE FROM houses WHERE id = :h"), {"h": house})
    after = _log_row(conn, log_id)
    assert after[:4] == before[:4]  # time, role, action, details unchanged
    assert after.house_id is None and after.parcel_id is None
    assert after.actor_user_id == before.actor_user_id


def test_deleting_user_row_nulls_actor(conn):
    owner, house, _, log_id = _linked_log(conn)
    conn.execute(text("DELETE FROM houses WHERE id = :h"), {"h": house})  # owner is RESTRICT
    conn.execute(text("DELETE FROM users WHERE id = :u"), {"u": owner})
    assert _log_row(conn, log_id).actor_user_id is None


def test_owner_with_houses_cannot_be_deleted_directly(conn):
    owner, _, _, _ = _linked_log(conn)
    fails(conn, lambda: conn.execute(text("DELETE FROM users WHERE id = :u"), {"u": owner}), DBAPIError)


def test_deleting_house_deletes_its_parcels_and_members(conn):
    owner, house, _, _ = _linked_log(conn)
    conn.execute(
        text(
            "INSERT INTO household_members (house_id, user_id, name, relationship, access_level) "
            "VALUES (:h, :u, 'Demo Owner', 'owner', 'full')"
        ),
        {"h": house, "u": owner},
    )
    conn.execute(text("DELETE FROM houses WHERE id = :h"), {"h": house})
    assert conn.execute(text("SELECT count(*) FROM parcels WHERE house_id = :h"), {"h": house}).scalar_one() == 0
    assert conn.execute(
        text("SELECT count(*) FROM household_members WHERE house_id = :h"), {"h": house}
    ).scalar_one() == 0


@pytest.mark.parametrize("table", sorted(AUTH_TABLES))
def test_auth_tables_exist(conn, table):
    assert table in _tables(conn)


# --- 0003: auth_tickets.phone_e164 ----------------------------------------------

def _ticket_columns(conn) -> set[str]:
    return {c["name"] for c in inspect(conn).get_columns("auth_tickets")}


def test_upgrade_and_downgrade_0003(migrated_engine):
    try:
        migrate_to(migrated_engine, "0002")
        with migrated_engine.connect() as c:
            assert "phone_e164" not in _ticket_columns(c)
            assert c.execute(text("SELECT version_num FROM alembic_version")).scalar_one() == "0002"
        migrate(migrated_engine, "head")
        with migrated_engine.connect() as c:
            assert "phone_e164" in _ticket_columns(c)
            assert c.execute(text("SELECT version_num FROM alembic_version")).scalar_one() == HEAD
    finally:
        migrate(migrated_engine, "head")


def test_ticket_phone_is_required_and_checked(conn):
    fails(conn, lambda: conn.execute(text(
        "INSERT INTO auth_tickets (phone_hash, purpose, ticket_hash, expires_at) "
        "VALUES (:p, 'signup', :t, now())"), {"p": h("x"), "t": h("t1")}), IntegrityError)
    fails(conn, lambda: conn.execute(text(
        "INSERT INTO auth_tickets (phone_hash, phone_e164, purpose, ticket_hash, expires_at) "
        "VALUES (:p, '12345', 'signup', :t, now())"), {"p": h("x"), "t": h("t2")}), IntegrityError)
