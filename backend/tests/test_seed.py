"""Seed tests, on geopost_test only (the conn fixture is rolled back)."""

import datetime as dt

import pytest
from sqlalchemy import text

from app import seed


@pytest.mark.parametrize("env", ["production", "prod", "test", "DEV", ""])
def test_seed_refuses_unless_app_env_is_dev(use_database_url, test_database_url, monkeypatch, env, capsys):
    use_database_url(test_database_url)
    monkeypatch.setenv("APP_ENV", env)
    # If it did not refuse, it would need the engine: make that fail loudly.
    monkeypatch.setattr(seed, "get_engine", lambda: pytest.fail("seed touched the database"))
    with pytest.raises(seed.SeedRefused):
        seed.check_allowed()
    assert seed.main() == 1
    assert "refused" in capsys.readouterr().err


def test_seed_refuses_a_remote_database(use_database_url, monkeypatch):
    use_database_url("postgresql+psycopg://u:p@db.example.com:5432/geopost")
    monkeypatch.setenv("APP_ENV", "dev")
    monkeypatch.setattr(seed, "get_engine", lambda: pytest.fail("seed touched the database"))
    assert seed.main() == 1


def test_seed_twice_gives_no_duplicates(conn):
    today = dt.date(2026, 11, 27)
    first = seed.run(conn, today=today)
    assert first == {
        "users": 9, "houses": 6, "household_members": 9,
        "delivery_partners": 2, "parcels": 6, "access_log": 0,
    }
    after_first = seed.counts(conn)
    second = seed.run(conn, today=today)
    assert set(second.values()) == {0}
    assert seed.counts(conn) == after_first


def test_seed_data_is_fake(conn):
    seed.run(conn, today=dt.date(2026, 11, 27))
    phones = conn.execute(text("SELECT phone_e164 FROM users")).scalars().all()
    assert phones and all(p.startswith("+999") for p in phones)
    # Entrance points are in the sea near 0,0, far from the pilot area (~11 N, 76 E).
    far = conn.execute(text(
        "SELECT count(*) FROM houses WHERE abs(ST_Y(entrance_point::geometry)) > 0.1 "
        "OR abs(ST_X(entrance_point::geometry)) > 0.1"
    )).scalar_one()
    assert far == 0
    roles = dict(conn.execute(text("SELECT role, count(*) FROM users GROUP BY role")).all())
    assert roles == {"admin": 1, "delivery_partner": 2, "resident": 6}


def _owners(conn) -> dict[str, tuple[str, str]]:
    """house_code -> (owner name, owner's household_members user_id matches owner)."""
    return {
        code: (name, linked)
        for code, name, linked in conn.execute(text(
            "SELECT h.house_code, u.display_name, "
            "  bool_or(m.user_id = h.owner_user_id AND m.relationship = 'owner') "
            "FROM houses h JOIN users u ON u.id = h.owner_user_id "
            "LEFT JOIN household_members m ON m.house_id = h.id "
            "GROUP BY h.house_code, u.display_name"
        )).all()
    }


def test_one_resident_per_house(conn):
    seed.run(conn, today=dt.date(2026, 11, 27))
    rows = conn.execute(text(
        "SELECT u.role, count(h.id) FROM users u LEFT JOIN houses h ON h.owner_user_id = u.id "
        "WHERE u.role = 'resident' GROUP BY u.id, u.role"
    )).all()
    assert len(rows) == 6 and all(n == 1 for _, n in rows)
    owners = _owners(conn)
    assert owners[seed.ROSE_COTTAGE] == ("Rashid Ali", True)
    assert len({name for name, _ in owners.values()}) == 6
    assert all(linked for _, linked in owners.values())


def test_seed_corrects_a_database_seeded_by_the_old_version(conn):
    today = dt.date(2026, 11, 27)
    seed.run(conn, today=today)
    # Recreate the old layout: Rashid Ali owns every house, other owners unlinked.
    conn.execute(text(
        "UPDATE houses SET owner_user_id = (SELECT id FROM users WHERE display_name = 'Rashid Ali')"
    ))
    conn.execute(text(
        "UPDATE household_members SET user_id = NULL WHERE relationship = 'owner' AND name <> 'Rashid Ali'"
    ))
    assert len({name for name, _ in _owners(conn).values()}) == 1
    before = seed.counts(conn)
    added = seed.run(conn, today=today)
    owners = _owners(conn)
    assert len({name for name, _ in owners.values()}) == 6
    assert all(linked for _, linked in owners.values())
    assert set(added.values()) == {0}
    assert seed.counts(conn) == before


def test_linked_member_rows_hold_their_users_last4(conn):
    seed.run(conn, today=dt.date(2026, 11, 27))
    rows = conn.execute(text(
        "SELECT m.phone_last4, right(u.phone_e164, 4) FROM household_members m "
        "JOIN users u ON u.id = m.user_id"
    )).all()
    assert len(rows) == 6 and all(a == b for a, b in rows)


def test_unlinked_member_digits_match_no_seed_user(conn):
    seed.run(conn, today=dt.date(2026, 11, 27))
    unlinked = set(conn.execute(text(
        "SELECT phone_last4 FROM household_members WHERE user_id IS NULL AND phone_last4 IS NOT NULL"
    )).scalars())
    user_last4 = set(conn.execute(text("SELECT right(phone_e164, 4) FROM users")).scalars())
    assert unlinked and not unlinked & user_last4


def test_every_seeded_house_has_one_linked_owner_row(conn):
    seed.run(conn, today=dt.date(2026, 11, 27))
    rows = conn.execute(text(
        "SELECT h.house_code, count(m.id) FILTER (WHERE m.relationship = 'owner'), "
        "  bool_and(m.user_id = h.owner_user_id AND m.access_level = 'full') "
        "  FILTER (WHERE m.relationship = 'owner') "
        "FROM houses h LEFT JOIN household_members m ON m.house_id = h.id GROUP BY h.house_code"
    )).all()
    assert len(rows) == 6 and all(n == 1 and ok for _, n, ok in rows)


def test_seed_fixes_old_last4_and_adds_a_missing_owner_row(conn):
    today = dt.date(2026, 11, 27)
    seed.run(conn, today=today)
    # Older seeds stored digits that matched no user; one house loses its owner row.
    conn.execute(text("UPDATE household_members SET phone_last4 = '4521' WHERE relationship = 'owner'"))
    conn.execute(text(
        "DELETE FROM household_members WHERE relationship = 'owner' AND house_id = "
        "(SELECT id FROM houses WHERE house_code = 'GP-3QD-71N-K28')"
    ))
    seed.run(conn, today=today)
    test_linked_member_rows_hold_their_users_last4(conn)
    test_every_seeded_house_has_one_linked_owner_row(conn)
