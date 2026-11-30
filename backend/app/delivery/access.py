"""Which parcels a delivery partner may use: the ONE place that decides it.

parcel_for(conn, user, parcel_id, now) -> Parcel (access "open" or "ended") or None.

- The user must be a delivery partner with an approved delivery_partners row
  and an active account; anyone else raises AuthError 403 wrong_role
  (residents, admins, a blocked partner).
- None: the parcel does not exist, is assigned to another partner, or is not
  for today (the date in Asia/Kolkata). Endpoints answer 404 not_found, so a
  partner never learns about parcels or houses that are not theirs today.
- "open": status 'assigned' and access_ends_at IS NULL.
- "ended": the partner completed it or reported a problem (access_ends_at
  set). Endpoints answer 410 access_ended (the app shows "Delivery completed").
"""

import datetime as dt
import uuid
from dataclasses import dataclass

from sqlalchemy import Connection, text

from app.auth.common import AuthError
from app.delivery.days import delivery_today
from app.houses.access import parse_id

OPEN, ENDED = "open", "ended"

_PARTNER_SQL = text(
    "SELECT dp.id FROM delivery_partners dp JOIN users u ON u.id = dp.user_id "
    "WHERE dp.user_id = :u AND dp.status = 'approved' AND u.status = 'active' "
    "AND u.role = 'delivery_partner'"
)
_PARCEL_SQL = text(
    "SELECT p.id, p.house_id, p.status::text AS status, p.access_ends_at "
    "FROM parcels p WHERE p.id = :p AND p.assigned_partner_id = :pt AND p.delivery_date = :today"
)


@dataclass(frozen=True)
class Parcel:
    id: uuid.UUID
    house_id: uuid.UUID
    partner_id: uuid.UUID
    status: str
    access: str  # OPEN or ENDED


def approved_partner_id(conn: Connection, user) -> uuid.UUID:
    """The caller's delivery_partners id; 403 wrong_role for anyone else."""
    if user is None or getattr(user, "role", None) != "delivery_partner":
        raise AuthError(403, "wrong_role")
    partner_id = conn.execute(_PARTNER_SQL, {"u": user.id}).scalar_one_or_none()
    if partner_id is None:  # blocked (B2 sign-in already refuses them; this is the second guard)
        raise AuthError(403, "wrong_role")
    return partner_id


def parcel_for(conn: Connection, user, parcel_id, now: dt.datetime) -> Parcel | None:
    partner_id = approved_partner_id(conn, user)
    pid = parse_id(parcel_id)
    if pid is None:
        return None
    row = conn.execute(
        _PARCEL_SQL, {"p": pid, "pt": partner_id, "today": delivery_today(now)}
    ).one_or_none()
    if row is None:
        return None
    is_open = row.status == "assigned" and row.access_ends_at is None
    return Parcel(row.id, row.house_id, partner_id, row.status, OPEN if is_open else ENDED)


def access_for(conn: Connection, user, parcel_id, now: dt.datetime) -> str | None:
    """"open", "ended" or None (see the module text)."""
    parcel = parcel_for(conn, user, parcel_id, now)
    return parcel.access if parcel else None
