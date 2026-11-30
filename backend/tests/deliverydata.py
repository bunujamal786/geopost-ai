"""Fake delivery data for the B4 tests (geopost_test only).

Phone numbers are +999 (dev-only range); points are in the sea near 0°, 0°.
The fake clock starts at 2026-11-27 10:00 UTC = 15:30 in India, so "today"
is 2026-11-27.
"""

import datetime as dt
import uuid
from dataclasses import dataclass

from app.delivery.days import delivery_today
from tests.authdata import make_user, phone
from tests.housedata import POINT_A, POINT_B, make_house, token_for

POINT_C = (-0.03579, 0.01357)  # (lat, lon), a third fake point
PARTNER, OTHER_PARTNER, BLOCKED, OWNER_A, OWNER_B, OWNER_C, RESIDENT, ADMIN = 11, 12, 13, 21, 22, 23, 31, 1


def add_parcel(api, house, partner_user, day: dt.date, recipient="Demo Recipient", status="assigned",
               ended_at=None, handed_to=None, reason=None):
    partner_id = api.scalar("SELECT id FROM delivery_partners WHERE user_id = :u", u=partner_user)
    return api.scalar(
        "INSERT INTO parcels (house_id, assigned_partner_id, delivery_date, recipient_name, status, "
        "access_ends_at, handed_to, completed_at, problem_reason) VALUES (:h, :p, :d, :n, "
        "CAST(:s AS parcel_status), :e, CAST(:ht AS parcel_handed_to), "
        "CASE WHEN :s = 'delivered' THEN CAST(:e AS timestamptz) END, CAST(:r AS problem_reason)) RETURNING id",
        h=house, p=partner_id, d=day, n=recipient, s=status, e=ended_at, ht=handed_to, r=reason,
    )


@dataclass
class DWorld:
    today: dt.date
    partner: object
    other_partner: object
    owner_a: object
    owner_b: object
    house_a: object        # consent + calls, MY open parcel
    house_b: object        # MY delivered parcel today
    house_c: object        # no parcel for me: only the other partner's
    mine: object           # open, today, me, house A
    done: object           # delivered today by me, house B
    other: object          # open, today, the OTHER partner, house C
    yesterday: object      # open, yesterday, me, house A
    token: str
    token_other: str
    token_blocked: str
    token_owner_a: str
    token_resident: str
    token_admin: str


def make_dworld(api) -> DWorld:
    today = delivery_today(api.clock.now)
    partner = make_user(api, PARTNER, role="delivery_partner", password=None, name="Ravi Kumar")
    other = make_user(api, OTHER_PARTNER, role="delivery_partner", password=None, name="Other Partner")
    blocked = make_user(api, BLOCKED, role="delivery_partner", password=None, partner_status="blocked")
    owner_a = make_user(api, OWNER_A, password=None, name="Owner A")
    owner_b = make_user(api, OWNER_B, password=None, name="Owner B")
    owner_c = make_user(api, OWNER_C, password=None, name="Owner C")
    resident = make_user(api, RESIDENT, password=None)
    admin = make_user(api, ADMIN, role="admin", password=None)
    house_a = make_house(api, owner_a, "GP-AAA-AAA-AAA", POINT_A, name="House A", owner_name="Asha Menon",
                         owner_last4=phone(OWNER_A)[-4:])
    house_b = make_house(api, owner_b, "GP-BBB-BBB-BBB", POINT_B, name="House B", owner_last4=phone(OWNER_B)[-4:])
    house_c = make_house(api, owner_c, "GP-CCC-CCC-CCC", POINT_C, name="House C", owner_last4=phone(OWNER_C)[-4:])
    api.sql("UPDATE houses SET delivery_consent = true, calls_allowed = true WHERE id = :h", h=house_a)
    mine = add_parcel(api, house_a, partner, today, "Asha Menon")
    done = add_parcel(api, house_b, partner, today, "Bala B", status="delivered",
                      ended_at=api.clock.now - dt.timedelta(hours=1), handed_to="neighbour")
    other_p = add_parcel(api, house_c, other, today, "Chitra C")
    yesterday = add_parcel(api, house_a, partner, today - dt.timedelta(days=1), "Asha Menon")
    return DWorld(
        today, partner, other, owner_a, owner_b, house_a, house_b, house_c, mine, done, other_p, yesterday,
        token_for(api, partner, "delivery_partner"), token_for(api, other, "delivery_partner"),
        token_for(api, blocked, "delivery_partner"), token_for(api, owner_a),
        token_for(api, resident), token_for(api, admin, "admin"),
    )


def random_id() -> str:
    return str(uuid.uuid4())
