"""Fake house data for the B3 tests (geopost_test only).

Phone numbers are +999 (dev-only range); points are in the sea near 0°, 0°.
"""

from dataclasses import dataclass

from app.auth import sessions
from tests.authdata import make_user, phone

# Fake points with digits that are easy to look for in logs and answers.
POINT_A = (-0.01234, 0.04567)  # (lat, lon)
POINT_B = (-0.07891, 0.02468)


def token_for(api, user_id, role: str = "resident") -> str:
    """A session token without the slow password log-in."""
    with api.engine.begin() as c:
        return sessions.create_session(c, user_id, role, api.clock.now)["token"]


def make_house(api, owner_id, code: str, point=POINT_A, name: str = "Demo House",
               landmarks=("Blue gate",), note: str | None = "Ring the bell.",
               owner_name: str = "Demo Owner", owner_last4: str | None = None):
    """A house plus its owner member row. Returns the house id."""
    lat, lon = point
    house_id = api.scalar(
        "INSERT INTO houses (house_code, owner_user_id, house_name, road, area, pin_code, "
        "entrance_point, entrance_note, landmarks) VALUES (:c, :o, :n, 'Demo Road', 'Demo Area', "
        "'676121', ST_GeogFromText(:pt), :note, :lm) RETURNING id",
        c=code, o=owner_id, n=name, pt=f"SRID=4326;POINT({lon} {lat})", note=note, lm=list(landmarks),
    )
    add_member(api, house_id, owner_id, "full", relationship="owner", name=owner_name, last4=owner_last4)
    return house_id


def add_member(api, house_id, user_id=None, access: str = "id_only", relationship: str = "spouse",
               name: str = "Demo Member", last4: str | None = None):
    return api.scalar(
        "INSERT INTO household_members (house_id, user_id, name, relationship, access_level, phone_last4) "
        "VALUES (:h, :u, :n, CAST(:r AS member_relationship), CAST(:a AS member_access), :l) RETURNING id",
        h=house_id, u=user_id, n=name, r=relationship, a=access, l=last4,
    )


@dataclass
class World:
    a: object            # resident A (user id)
    b: object            # resident B
    house_a: object
    house_b: object
    b_owner_row: object  # B's owner member row
    m_only: object       # resident linked to house B with id_only
    m_entr: object       # resident linked to house B with id_and_entrance
    token_a: str
    token_b: str
    token_only: str
    token_entr: str
    token_partner: str
    token_admin: str


def make_world(api) -> World:
    a = make_user(api, 1, password=None, name="Resident A")
    b = make_user(api, 2, password=None, name="Resident B")
    m_only = make_user(api, 3, password=None, name="Member Only")
    m_entr = make_user(api, 4, password=None, name="Member Entrance")
    partner = make_user(api, 5, role="delivery_partner", password=None)
    admin = make_user(api, 6, role="admin", password=None)
    house_a = make_house(api, a, "GP-AAA-AAA-AAA", POINT_A, name="House A", owner_last4=phone(1)[-4:])
    house_b = make_house(api, b, "GP-BBB-BBB-BBB", POINT_B, name="House B", owner_last4=phone(2)[-4:])
    b_owner_row = api.scalar(
        "SELECT id FROM household_members WHERE house_id = :h AND relationship = 'owner'", h=house_b
    )
    add_member(api, house_b, m_only, "id_only", name="Linked Only", last4=phone(3)[-4:])
    add_member(api, house_b, m_entr, "id_and_entrance", name="Linked Entrance", last4=phone(4)[-4:])
    return World(
        a, b, house_a, house_b, b_owner_row, m_only, m_entr,
        token_for(api, a), token_for(api, b), token_for(api, m_only), token_for(api, m_entr),
        token_for(api, partner, "delivery_partner"), token_for(api, admin, "admin"),
    )
