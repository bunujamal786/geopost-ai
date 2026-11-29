"""Migration 0004 on geopost_test: GPS readings, entrance source, text rules,
house_photos. All data is fake; points are near 0°, 0°.
"""

import hashlib
import uuid

import pytest
from sqlalchemy import inspect, text
from sqlalchemy.exc import IntegrityError

from tests.conftest import HEAD, migrate, migrate_to
from tests.test_migrations import add_house, add_user, fails

READING_COLS = {
    "inside_point", "inside_accuracy_m", "inside_captured_at",
    "entrance_gps_point", "entrance_gps_accuracy_m", "entrance_gps_captured_at",
}


def _house_cols(conn) -> set[str]:
    return set(conn.execute(text(
        "SELECT column_name FROM information_schema.columns WHERE table_name = 'houses'"
    )).scalars())


def test_upgrade_and_downgrade_0004(migrated_engine):
    try:
        migrate_to(migrated_engine, "0003")
        with migrated_engine.connect() as c:
            assert "house_photos" not in inspect(c).get_table_names()
            assert _house_cols(c) & (READING_COLS | {"entrance_source"}) == set()
            assert c.execute(text("SELECT version_num FROM alembic_version")).scalar_one() == "0003"
        migrate(migrated_engine, "head")
        with migrated_engine.connect() as c:
            assert "house_photos" in inspect(c).get_table_names()
            assert READING_COLS | {"entrance_source"} <= _house_cols(c)
            assert c.execute(text("SELECT version_num FROM alembic_version")).scalar_one() == HEAD
    finally:
        migrate(migrated_engine, "head")


def _set_reading(conn, house, prefix: str, point, accuracy, at):
    conn.execute(
        text(
            f"UPDATE houses SET {prefix}_point = ST_GeogFromText(:pt), "
            f"{prefix}_accuracy_m = :acc, {prefix}_captured_at = :at WHERE id = :h"
        ),
        {"pt": point, "acc": accuracy, "at": at, "h": house},
    )


@pytest.mark.parametrize("prefix", ["inside", "entrance_gps"])
@pytest.mark.parametrize(
    "point,accuracy,at",
    [
        ("SRID=4326;POINT(0.001 -0.001)", None, None),
        (None, 8.0, None),
        (None, None, "2026-11-29T10:00:00Z"),
        ("SRID=4326;POINT(0.001 -0.001)", 8.0, None),
        (None, 8.0, "2026-11-29T10:00:00Z"),
    ],
)
def test_partial_reading_is_refused(conn, prefix, point, accuracy, at):
    house = add_house(conn, add_user(conn))
    fails(conn, lambda: _set_reading(conn, house, prefix, point, accuracy, at), IntegrityError)


@pytest.mark.parametrize("prefix", ["inside", "entrance_gps"])
def test_full_reading_is_accepted_and_accuracy_range(conn, prefix):
    house = add_house(conn, add_user(conn))
    _set_reading(conn, house, prefix, "SRID=4326;POINT(0.001 -0.001)", 8.0, "2026-11-29T10:00:00Z")
    _set_reading(conn, house, prefix, None, None, None)  # all NULL again is fine
    for bad in (-1.0, 1000.5):
        fails(conn, lambda bad=bad: _set_reading(
            conn, house, prefix, "SRID=4326;POINT(0.001 -0.001)", bad, "2026-11-29T10:00:00Z"
        ), IntegrityError)


def test_entrance_source_defaults_to_resident_confirmed(conn):
    house = add_house(conn, add_user(conn))
    assert conn.execute(text("SELECT entrance_source::text FROM houses WHERE id = :h"), {"h": house}
                        ).scalar_one() == "resident_confirmed"


@pytest.mark.parametrize(
    "column,value",
    [
        ("house_name", "x" * 61), ("road", "x" * 81), ("area", "x" * 81),
        ("pin_code", "012345"), ("entrance_note", "x" * 201),
    ],
)
def test_house_text_rules(conn, column, value):
    house = add_house(conn, add_user(conn))
    fails(conn, lambda: conn.execute(
        text(f"UPDATE houses SET {column} = :v WHERE id = :h"), {"v": value, "h": house}
    ), IntegrityError)


@pytest.mark.parametrize(
    "landmarks",
    [["a"] * 7, ["x" * 41], [""], ["   "]],
)
def test_landmark_rules(conn, landmarks):
    house = add_house(conn, add_user(conn))
    fails(conn, lambda: conn.execute(
        text("UPDATE houses SET landmarks = :l WHERE id = :h"), {"l": landmarks, "h": house}
    ), IntegrityError)
    conn.execute(text("UPDATE houses SET landmarks = :l WHERE id = :h"),
                 {"l": ["x" * 40] + ["b"] * 5, "h": house})


@pytest.mark.parametrize("name", ["", "   ", "x" * 61])
def test_member_name_rules(conn, name):
    house = add_house(conn, add_user(conn))
    fails(conn, lambda: conn.execute(text(
        "INSERT INTO household_members (house_id, name, relationship) VALUES (:h, :n, 'spouse')"
    ), {"h": house, "n": name}), IntegrityError)


def add_photo(conn, house, kind="gate", file_name=None, content_type="image/jpeg", size=100,
              sha=None):
    return conn.execute(
        text(
            "INSERT INTO house_photos (house_id, kind, file_name, content_type, bytes, sha256) "
            "VALUES (:h, CAST(:k AS photo_kind), :f, :c, :b, :s) RETURNING id"
        ),
        {"h": house, "k": kind, "f": file_name or str(uuid.uuid4()), "c": content_type,
         "b": size, "s": sha or hashlib.sha256(b"x").hexdigest()},
    ).scalar_one()


def test_one_photo_per_house_and_kind(conn):
    house = add_house(conn, add_user(conn))
    add_photo(conn, house, "gate")
    add_photo(conn, house, "house")
    fails(conn, lambda: add_photo(conn, house, "gate"), IntegrityError)


def test_photo_file_name_is_unique(conn):
    owner = add_user(conn)
    a, b = add_house(conn, owner), add_house(conn, owner)
    name = str(uuid.uuid4())
    add_photo(conn, a, file_name=name)
    fails(conn, lambda: add_photo(conn, b, file_name=name), IntegrityError)


@pytest.mark.parametrize(
    "kw",
    [
        {"file_name": "GP-7K4-92M-Q31.jpg"}, {"file_name": "rose-cottage"},
        {"file_name": str(uuid.uuid4()).upper()}, {"file_name": str(uuid.uuid4()) + ".jpg"},
        {"content_type": "image/gif"}, {"size": 0}, {"size": 5242881}, {"sha": "abc"},
    ],
)
def test_photo_row_rules(conn, kw):
    house = add_house(conn, add_user(conn))
    fails(conn, lambda: add_photo(conn, house, **kw), IntegrityError)


def test_photo_kind_values(conn):
    house = add_house(conn, add_user(conn))
    fails(conn, lambda: add_photo(conn, house, kind="selfie"))


def test_deleting_a_house_deletes_its_photo_rows(conn):
    house = add_house(conn, add_user(conn))
    add_photo(conn, house, "gate")
    add_photo(conn, house, "house")
    conn.execute(text("DELETE FROM houses WHERE id = :h"), {"h": house})
    assert conn.execute(text("SELECT count(*) FROM house_photos WHERE house_id = :h"), {"h": house}
                        ).scalar_one() == 0
