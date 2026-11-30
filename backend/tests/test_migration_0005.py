"""Migration 0005 on geopost_test: saved match time, problem reasons, parcel
rules, parcel_photos. All data is fake; points are near 0°, 0°.
"""

import datetime as dt
import hashlib
import uuid

import pytest
from sqlalchemy import inspect, text
from sqlalchemy.exc import DBAPIError, IntegrityError

from tests.conftest import HEAD, migrate, migrate_to
from tests.test_migrations import add_house, add_partner, add_user, fails

NOW = dt.datetime(2026, 11, 30, 10, 0, tzinfo=dt.UTC)
REASONS = ["wrong_pin", "nobody_answered", "gate_locked", "address_mismatch", "other"]


def _parcel_cols(conn) -> set[str]:
    return set(conn.execute(text(
        "SELECT column_name FROM information_schema.columns WHERE table_name = 'parcels'"
    )).scalars())


def test_upgrade_and_downgrade_0005(migrated_engine):
    try:
        migrate_to(migrated_engine, "0004")
        with migrated_engine.connect() as c:
            assert "parcel_photos" not in inspect(c).get_table_names()
            assert _parcel_cols(c) & {"label_checked_at", "problem_reason"} == set()
            assert c.execute(text("SELECT count(*) FROM pg_type WHERE typname = 'problem_reason'")).scalar() == 0
            assert c.execute(text("SELECT version_num FROM alembic_version")).scalar_one() == "0004"
        migrate(migrated_engine, "head")
        with migrated_engine.connect() as c:
            assert "parcel_photos" in inspect(c).get_table_names()
            assert {"label_checked_at", "problem_reason"} <= _parcel_cols(c)
            values = c.execute(text("SELECT unnest(enum_range(NULL::problem_reason))::text")).scalars().all()
            assert values == REASONS
            assert c.execute(text("SELECT version_num FROM alembic_version")).scalar_one() == HEAD == "0005"
    finally:
        migrate(migrated_engine, "head")


def _world(conn):
    house = add_house(conn, add_user(conn))
    partner = add_partner(conn, add_user(conn, role="delivery_partner"))
    return house, partner


def add_parcel(conn, house, partner, status="assigned", handed_to=None, completed_at=None,
               access_ends_at=None, problem_reason=None) -> str:
    return conn.execute(
        text(
            "INSERT INTO parcels (house_id, assigned_partner_id, delivery_date, recipient_name, status, "
            "handed_to, completed_at, access_ends_at, problem_reason) VALUES (:h, :p, '2026-11-30', "
            "'Demo Person', CAST(:s AS parcel_status), CAST(:ht AS parcel_handed_to), :c, :e, "
            "CAST(:r AS problem_reason)) RETURNING id"
        ),
        {"h": house, "p": partner, "s": status, "ht": handed_to, "c": completed_at,
         "e": access_ends_at, "r": problem_reason},
    ).scalar_one()


GOOD = {
    "open": {},
    "assigned with an end (old seed rows)": {"access_ends_at": NOW},
    "delivered": {"status": "delivered", "handed_to": "neighbour", "completed_at": NOW, "access_ends_at": NOW},
    **{f"problem {r}": {"status": "problem", "problem_reason": r, "access_ends_at": NOW} for r in REASONS},
}
BAD = {
    "problem without reason": {"status": "problem", "access_ends_at": NOW},
    "reason without problem": {"problem_reason": "gate_locked"},
    "reason on delivered": {"status": "delivered", "handed_to": "resident", "completed_at": NOW,
                            "access_ends_at": NOW, "problem_reason": "other"},
    "delivered without handed_to": {"status": "delivered", "completed_at": NOW, "access_ends_at": NOW},
    "delivered without completed_at": {"status": "delivered", "handed_to": "resident", "access_ends_at": NOW},
    "delivered without access end": {"status": "delivered", "handed_to": "resident", "completed_at": NOW},
    "problem without access end": {"status": "problem", "problem_reason": "other"},
}


@pytest.mark.parametrize("name", GOOD)
def test_parcel_rules_accept(conn, name):
    add_parcel(conn, *_world(conn), **GOOD[name])


@pytest.mark.parametrize("name", BAD)
def test_parcel_rules_refuse(conn, name):
    house, partner = _world(conn)
    fails(conn, lambda: add_parcel(conn, house, partner, **BAD[name]), IntegrityError)


def test_problem_reason_has_no_free_text(conn):
    house, partner = _world(conn)
    fails(conn, lambda: add_parcel(conn, house, partner, status="problem", access_ends_at=NOW,
                                   problem_reason="dog bit me"), DBAPIError)


def test_label_checked_at_is_a_time_only(conn):
    house, partner = _world(conn)
    parcel = add_parcel(conn, house, partner)
    conn.execute(text("UPDATE parcels SET label_checked_at = :t WHERE id = :p"), {"t": NOW, "p": parcel})
    col = conn.execute(text(
        "SELECT data_type FROM information_schema.columns WHERE table_name = 'parcels' "
        "AND column_name = 'label_checked_at'"
    )).scalar_one()
    assert col == "timestamp with time zone"


def add_proof(conn, parcel, file_name=None, content_type="image/jpeg", size=100, sha=None,
              delete_after=None) -> str:
    return conn.execute(
        text(
            "INSERT INTO parcel_photos (parcel_id, file_name, content_type, bytes, sha256, delete_after) "
            "VALUES (:p, :f, :c, :b, :s, :d) RETURNING id"
        ),
        {"p": parcel, "f": file_name or str(uuid.uuid4()), "c": content_type, "b": size,
         "s": sha or hashlib.sha256(b"x").hexdigest(), "d": delete_after},
    ).scalar_one()


def test_one_proof_photo_per_parcel(conn):
    parcel = add_parcel(conn, *_world(conn))
    add_proof(conn, parcel)
    fails(conn, lambda: add_proof(conn, parcel), IntegrityError)


def test_proof_file_name_is_unique(conn):
    house, partner = _world(conn)
    a, b = add_parcel(conn, house, partner), add_parcel(conn, house, partner)
    name = str(uuid.uuid4())
    add_proof(conn, a, file_name=name)
    fails(conn, lambda: add_proof(conn, b, file_name=name), IntegrityError)


@pytest.mark.parametrize(
    "kw",
    [
        {"file_name": "GP-7K4-92M-Q31.jpg"},
        {"file_name": "../../etc/passwd"},
        {"content_type": "image/heic"},
        {"size": 0},
        {"size": 5242881},
        {"sha": "not-a-hash"},
    ],
)
def test_proof_row_rules(conn, kw):
    parcel = add_parcel(conn, *_world(conn))
    fails(conn, lambda: add_proof(conn, parcel, **kw), IntegrityError)


def test_proof_sizes_at_the_limits_are_fine(conn):
    house, partner = _world(conn)
    add_proof(conn, add_parcel(conn, house, partner), size=1)
    add_proof(conn, add_parcel(conn, house, partner), size=5242880, delete_after=NOW + dt.timedelta(days=30))


def test_deleting_a_parcel_deletes_its_photo_row(conn):
    parcel = add_parcel(conn, *_world(conn))
    add_proof(conn, parcel)
    conn.execute(text("DELETE FROM parcels WHERE id = :p"), {"p": parcel})
    assert conn.execute(text("SELECT count(*) FROM parcel_photos WHERE parcel_id = :p"), {"p": parcel}
                        ).scalar_one() == 0


def test_deleting_the_uploader_keeps_the_photo_row(conn):
    house, partner = _world(conn)
    parcel = add_parcel(conn, house, partner)
    uploader = add_user(conn)
    photo = add_proof(conn, parcel)
    conn.execute(text("UPDATE parcel_photos SET uploaded_by = :u WHERE id = :i"), {"u": uploader, "i": photo})
    conn.execute(text("DELETE FROM users WHERE id = :u"), {"u": uploader})
    assert conn.execute(text("SELECT uploaded_by FROM parcel_photos WHERE id = :i"), {"i": photo}
                        ).scalar_one() is None
