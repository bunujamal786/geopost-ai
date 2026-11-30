"""/api/v1/delivery: what an approved delivery partner sees and does (B4).

Every endpoint goes through app.delivery.deps (access.py decides). A parcel
that is not mine for today answers 404 {"error": "not_found"}; a parcel I
completed or reported a problem for answers 410 {"error": "access_ended"}.
The partner's position comes only in a POST body, is used for one distance
calculation and is never stored or logged. No coordinates in the Today list.
"""

import datetime as dt
import math
from typing import Annotated, Any

from fastapi import APIRouter, Body
from sqlalchemy import text

from app.auth import audit
from app.auth.common import error
from app.delivery.days import delivery_today
from app.delivery.deps import Db, Now, Partner
from app.houses.rules import ABSENT, Check, Invalid, point_wkt

router = APIRouter(prefix="/delivery", tags=["delivery"])

OptionalBody = Annotated[dict[str, Any] | None, Body()]

_TODAY_SQL = text(
    "SELECT p.id, p.status::text AS status, p.access_ends_at, p.label_checked_at IS NOT NULL AS label_checked, "
    "  p.recipient_name, h.house_code, h.house_name, h.road, h.area, h.pin_code, h.landmarks, "
    "  (SELECT right(u.phone_e164, 4) FROM users u WHERE u.id = h.owner_user_id) AS owner_last4, "
    "  CASE WHEN CAST(:origin AS text) IS NOT NULL AND p.status = 'assigned' AND p.access_ends_at IS NULL "
    "       THEN ST_Distance(h.entrance_point, ST_GeogFromText(CAST(:origin AS text))) END AS distance "
    "FROM parcels p JOIN houses h ON h.id = p.house_id "
    "WHERE p.assigned_partner_id = :pt AND p.delivery_date = :today "
    "ORDER BY (p.status = 'assigned' AND p.access_ends_at IS NULL) DESC, distance NULLS LAST, "
    "  p.created_at, h.house_code"
)


def round_50(metres: float) -> int:
    """To the nearest 50 m (25 -> 50, 74 -> 50, 75 -> 100)."""
    return math.floor(metres / 50 + 0.5) * 50


@router.post("/today")
def today(partner: Partner, conn: Db, now: Now, body: OptionalBody = None):
    """Today's parcels assigned to me (open first, nearest first; then done and problem)."""
    body = dict(body or {})
    if body.get("from", ABSENT) is None:
        body.pop("from")  # "from": null = no position
    c = Check(body, {"from"})
    origin = c.point("from", required=False)
    try:
        c.done()
    except Invalid as exc:
        return exc.response()
    rows = conn.execute(_TODAY_SQL, {
        "origin": None if origin is ABSENT else point_wkt(*origin),
        "pt": partner.partner_id, "today": delivery_today(now),
    }).all()
    items = []
    for r in rows:
        is_open = r.status == "assigned" and r.access_ends_at is None
        item = {
            "parcel_id": str(r.id), "status": r.status, "label_checked": r.label_checked,
            "recipient_name": r.recipient_name, "house_code": r.house_code, "house_name": r.house_name,
            "road": r.road, "area": r.area, "pin_code": r.pin_code, "landmarks": list(r.landmarks),
            "resident_phone_last4": r.owner_last4,
        }
        if is_open and r.distance is not None:
            item["distance_m"] = round_50(r.distance)
        items.append(item)
    audit.log(conn, "today_list_viewed", now, partner.user.id, "delivery_partner", {"count": len(items)})
    return {"date": delivery_today(now).isoformat(), "parcels": items}


_HISTORY_SQL = text(
    "SELECT p.recipient_name, h.house_name, p.status::text AS status, p.handed_to::text AS handed_to, "
    "  p.problem_reason::text AS problem_reason, coalesce(p.completed_at, p.access_ends_at) AS at "
    "FROM parcels p JOIN houses h ON h.id = p.house_id "
    "WHERE p.assigned_partner_id = :pt AND p.status IN ('delivered', 'problem') "
    "  AND coalesce(p.completed_at, p.access_ends_at) >= :since "
    "ORDER BY at DESC, p.id"
)


@router.get("/history")
def history(partner: Partner, conn: Db, now: Now, days: str = "7"):
    """My delivered and problem parcels of the last 1-30 days: names and times only."""
    if not (days.isdigit() and 1 <= int(days) <= 30):
        return error(422, "invalid_request", fields=["days"])
    rows = conn.execute(_HISTORY_SQL, {
        "pt": partner.partner_id, "since": now - dt.timedelta(days=int(days)),
    }).all()
    return {"parcels": [
        {"recipient_name": r.recipient_name, "house_name": r.house_name, "status": r.status,
         "handed_to": r.handed_to, "problem_reason": r.problem_reason, "at": r.at.isoformat()}
        for r in rows
    ]}
