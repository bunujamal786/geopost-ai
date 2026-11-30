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
        "delivery_partners": 2, "parcels": 7, "access_log": 0,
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


# --- B4: today's parcels (Asia/Kolkata), distances, older seed rows -------------------

TODAY = dt.date(2026, 11, 30)


def _parcel_rows(conn):
    return conn.execute(text(
        "SELECT h.house_code, u.phone_e164 AS partner, p.delivery_date, p.status::text AS status, "
        "  p.access_ends_at, p.handed_to::text AS handed_to, p.completed_at, "
        "  h.delivery_consent, h.calls_allowed "
        "FROM parcels p JOIN houses h ON h.id = p.house_id "
        "JOIN delivery_partners d ON d.id = p.assigned_partner_id JOIN users u ON u.id = d.user_id"
    )).mappings().all()


def test_todays_parcels_cover_every_b4_case(conn):
    seed.run(conn, today=TODAY)
    rows = _parcel_rows(conn)
    one, two = seed.PARTNERS[0]["phone"], seed.PARTNERS[1]["phone"]
    today_one = [r for r in rows if r["partner"] == one and r["delivery_date"] == TODAY]
    open_one = [r for r in today_one if r["status"] == "assigned"]
    assert len(today_one) == 5 and len(open_one) == 4
    assert all(r["access_ends_at"] is None for r in rows if r["status"] == "assigned")  # open = no end
    assert any(not r["delivery_consent"] for r in open_one)  # a house without delivery consent
    assert any(not r["calls_allowed"] for r in open_one if r["delivery_consent"])  # calls not allowed
    (done,) = [r for r in today_one if r["status"] == "delivered"]
    assert done["handed_to"] == "resident" and done["completed_at"] and done["access_ends_at"]
    (other,) = [r for r in rows if r["partner"] == two]
    assert other["delivery_date"] == TODAY and other["status"] == "assigned"
    (old,) = [r for r in rows if r["delivery_date"] == TODAY - dt.timedelta(days=1)]
    assert old["partner"] == one and old["status"] == "assigned" and old["access_ends_at"] is None


def test_houses_are_200_m_to_3_km_apart(conn):
    seed.run(conn, today=TODAY)
    dmin, dmax = conn.execute(text(
        "SELECT min(ST_Distance(a.entrance_point, b.entrance_point)), "
        "  max(ST_Distance(a.entrance_point, b.entrance_point)) "
        "FROM houses a JOIN houses b ON a.id < b.id"
    )).one()
    assert 200 <= dmin and dmax <= 3000, (dmin, dmax)


def test_default_today_is_the_delivery_day_in_kolkata(conn, monkeypatch):
    monkeypatch.setattr(seed, "delivery_today", lambda: dt.date(2026, 12, 25))
    seed.run(conn)
    dates = set(conn.execute(text("SELECT delivery_date FROM parcels")).scalars())
    assert dates == {dt.date(2026, 12, 25), dt.date(2026, 12, 24)}


def test_a_new_day_adds_that_days_parcels_only(conn):
    seed.run(conn, today=TODAY)
    added = seed.run(conn, today=TODAY + dt.timedelta(days=1))
    # 6 new today; the "yesterday" parcel of the new day is the old day's open one
    assert added["parcels"] == 6 and added["houses"] == 0


def test_seed_corrects_older_parcels_and_points(conn):
    seed.run(conn, today=TODAY)
    # Older layout: open parcels ended the next day at 10:42 UTC; houses on the old points.
    conn.execute(text(
        "UPDATE parcels SET access_ends_at = ((delivery_date + 1) + time '10:42') AT TIME ZONE 'UTC' "
        "WHERE status = 'assigned'"
    ))
    for i, h in enumerate(seed.HOUSES):
        conn.execute(text("UPDATE houses SET entrance_point = ST_GeogFromText(:pt) WHERE house_code = :c"),
                     {"pt": seed._old_point(i), "c": h[0]})
    # One resident moved their pin by hand: the seed must leave it alone.
    conn.execute(text(
        "UPDATE houses SET entrance_point = ST_GeogFromText('SRID=4326;POINT(0.0500 -0.0500)') "
        "WHERE house_code = :c"), {"c": seed.ROSE_COTTAGE})
    before = seed.counts(conn)
    seed.run(conn, today=TODAY)
    assert seed.counts(conn) == before
    assert conn.execute(text(
        "SELECT count(*) FROM parcels WHERE status = 'assigned' AND access_ends_at IS NOT NULL"
    )).scalar_one() == 0
    moved = dict(conn.execute(text(
        "SELECT house_code, round(ST_X(entrance_point::geometry)::numeric, 4)::text FROM houses"
    )).all())
    assert moved[seed.ROSE_COTTAGE] == "0.0500"
    assert moved["GP-3QD-71N-K28"] == "0.0045"


def test_seed_never_reopens_a_closed_parcel(conn):
    seed.run(conn, today=TODAY)
    conn.execute(text(
        "UPDATE parcels SET status = 'problem', problem_reason = 'gate_locked', access_ends_at = now() "
        "WHERE recipient_name = 'Rashid Ali'"
    ))
    seed.run(conn, today=TODAY)
    assert conn.execute(text(
        "SELECT status::text FROM parcels WHERE recipient_name = 'Rashid Ali'"
    )).scalar_one() == "problem"
