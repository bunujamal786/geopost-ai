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
        "users": 4, "houses": 6, "household_members": 9,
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
    assert roles == {"admin": 1, "delivery_partner": 2, "resident": 1}
