"""/api/v1/delivery: what an approved delivery partner sees and does (B4).

Every endpoint goes through app.delivery.deps (access.py decides). A parcel
that is not mine for today answers 404 {"error": "not_found"}; a parcel I
completed or reported a problem for answers 410 {"error": "access_ended"}.
The partner's position comes only in a POST body, is used for one distance
calculation and is never stored or logged. No coordinates in the Today list.
"""

import datetime as dt
import hashlib
import logging
import math
from typing import Annotated, Any

from fastapi import APIRouter, Body, Request, Response
from sqlalchemy import Connection, text
from starlette.concurrency import run_in_threadpool

from app.api.houses import PHOTO_HEADERS, PHOTO_KINDS, JsonBody, read_clean_photo
from app.auth import audit
from app.auth.common import Utf8JSONResponse, error
from app.db import after_commit, after_rollback
from app.delivery.days import delivery_today
from app.delivery.deps import Db, Now, OpenParcel, ParcelCtx, Partner
from app.houses import photo_store
from app.houses.rules import ABSENT, Check, Invalid, point_wkt

logger = logging.getLogger(__name__)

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


# --- the delivery house (item 6) ------------------------------------------------------

_PARCEL_SQL = text(
    "SELECT p.recipient_name, p.status::text AS status, h.house_code, h.house_name, h.road, h.area, "
    "  h.pin_code, round(ST_Y(h.entrance_point::geometry)::numeric, 5) AS lat, "
    "  round(ST_X(h.entrance_point::geometry)::numeric, 5) AS lon, h.entrance_note, h.landmarks, "
    "  h.delivery_consent, h.calls_allowed, "
    "  (SELECT u.display_name FROM users u WHERE u.id = h.owner_user_id) AS owner_name, "
    "  EXISTS (SELECT 1 FROM house_photos f WHERE f.house_id = h.id AND f.kind = 'gate') AS gate_photo, "
    "  EXISTS (SELECT 1 FROM house_photos f WHERE f.house_id = h.id AND f.kind = 'house') AS house_photo "
    "FROM parcels p JOIN houses h ON h.id = p.house_id WHERE p.id = :p"
)


def first_name(name: str | None) -> str | None:
    parts = (name or "").split()
    return parts[0] if parts else None


@router.get("/parcels/{parcel_id}")
def get_parcel(ctx: OpenParcel, conn: Db, now: Now):
    """The delivery house of my open parcel. The entrance is shown even without
    delivery consent (the in-app map); consent only allows the maps hand-off.
    GPS readings are never returned. Every view is logged."""
    r = conn.execute(_PARCEL_SQL, {"p": ctx.parcel.id}).one()
    audit.log(conn, "entrance_viewed", now, ctx.user.id, "delivery_partner",
              house_id=ctx.parcel.house_id, parcel_id=ctx.parcel.id)
    return {
        "parcel_id": str(ctx.parcel.id),
        "status": r.status,
        "recipient_name": r.recipient_name,
        "house_code": r.house_code,
        "house_name": r.house_name,
        "address": {"road": r.road, "area": r.area, "pin": r.pin_code},
        "entrance": {"lat": float(r.lat), "lon": float(r.lon)},
        "entrance_note": r.entrance_note,
        "landmarks": list(r.landmarks),
        "photos": {"gate": r.gate_photo, "house": r.house_photo},
        "navigation_allowed": r.delivery_consent,
        "calls_allowed": r.calls_allowed,
        "resident_first_name": first_name(r.owner_name),
    }


@router.get("/parcels/{parcel_id}/photos/{kind}")
def get_house_photo(kind: str, ctx: OpenParcel, conn: Db, now: Now):
    """The gate or house photo of my open parcel's house. Every view is logged."""
    if kind not in PHOTO_KINDS:
        return error(404, "not_found")
    row = conn.execute(
        text("SELECT file_name, content_type FROM house_photos WHERE house_id = :h "
             "AND kind = CAST(:k AS photo_kind)"), {"h": ctx.parcel.house_id, "k": kind},
    ).one_or_none()
    data = photo_store.read(row.file_name) if row else None
    if data is None:
        if row:
            logger.warning("photo file missing (run clean-photos)")
        return error(404, "not_found")
    audit.log(conn, "photo_viewed", now, ctx.user.id, "delivery_partner", {"kind": kind},
              house_id=ctx.parcel.house_id, parcel_id=ctx.parcel.id)
    return Response(content=data, media_type=row.content_type, headers=PHOTO_HEADERS)


# --- navigation, call request, saved match (item 7) -----------------------------------

def _house_flags(conn: Connection, ctx: ParcelCtx):
    return conn.execute(
        text("SELECT delivery_consent, calls_allowed FROM houses WHERE id = :h"), {"h": ctx.parcel.house_id}
    ).one()


@router.post("/parcels/{parcel_id}/navigation", status_code=204)
def start_navigation(ctx: OpenParcel, conn: Db, now: Now):
    """The maps hand-off ("Start navigation"): only with the resident's delivery consent."""
    if not _house_flags(conn, ctx).delivery_consent:
        return error(403, "no_consent")
    audit.log(conn, "navigation_started", now, ctx.user.id, "delivery_partner",
              house_id=ctx.parcel.house_id, parcel_id=ctx.parcel.id)
    return Response(status_code=204)


CALL_LIMIT, CALL_WINDOW = 3, dt.timedelta(minutes=10)
NOT_CONNECTED = {"connected": False, "reason": "calls_not_set_up"}


@router.post("/parcels/{parcel_id}/call")
def request_call(ctx: OpenParcel, conn: Db, now: Now):
    """A masked call request. There is no calling provider yet: logged, not connected.
    At most 3 requests per parcel in 10 minutes (counted from access_log)."""
    if not _house_flags(conn, ctx).calls_allowed:
        return error(403, "calls_not_allowed")
    conn.execute(text("SELECT 1 FROM parcels WHERE id = :p FOR UPDATE"), {"p": ctx.parcel.id})  # one at a time
    recent = conn.execute(
        text("SELECT at FROM access_log WHERE parcel_id = :p AND action = 'call_requested' AND at > :since "
             "ORDER BY at"), {"p": ctx.parcel.id, "since": now - CALL_WINDOW},
    ).scalars().all()
    if len(recent) >= CALL_LIMIT:
        wait = recent[-CALL_LIMIT] + CALL_WINDOW - now
        return error(429, "too_many_tries", retry_after=max(1, math.ceil(wait.total_seconds())))
    audit.log(conn, "call_requested", now, ctx.user.id, "delivery_partner",
              house_id=ctx.parcel.house_id, parcel_id=ctx.parcel.id)
    return Utf8JSONResponse(status_code=202, content=NOT_CONNECTED)


EMPTY_BODIES = (b"", b"{}")
MAX_EMPTY_BODY = 64  # read at most this much: a label's text is never held, parsed or stored


@router.post("/parcels/{parcel_id}/label-checked", status_code=204)
async def label_checked(request: Request, ctx: OpenParcel, conn: Db, now: Now):
    """r6 "Save match": only the time is stored, once. The body must be empty;
    anything sent (label text) is refused and neither logged nor stored."""
    try:
        raw = await photo_store.read_capped(request.stream(), MAX_EMPTY_BODY)
    except photo_store.TooLarge:
        raw = None
    if raw is None or raw.strip() not in EMPTY_BODIES:
        return error(422, "invalid_request")
    await run_in_threadpool(
        conn.execute,
        text("UPDATE parcels SET label_checked_at = :now WHERE id = :p AND label_checked_at IS NULL"),
        {"now": now, "p": ctx.parcel.id},
    )
    return Response(status_code=204)


# --- proof photo, complete, problem (item 8) ------------------------------------------

HANDED_TO = ("resident", "family_member", "neighbour", "left_at_gate")
PROBLEM_REASONS = ("wrong_pin", "nobody_answered", "gate_locked", "address_mismatch", "other")
PROOF_KEPT = dt.timedelta(days=30)


def _lock_open(conn: Connection, parcel_id) -> bool:
    """Lock the parcel row and check it is still open (two requests at once:
    only the first one completes it)."""
    return conn.execute(
        text("SELECT 1 FROM parcels WHERE id = :p AND status = 'assigned' AND access_ends_at IS NULL "
             "FOR UPDATE"), {"p": parcel_id},
    ).first() is not None


def _store_proof(conn: Connection, ctx: ParcelCtx, content_type: str, data: bytes, now: dt.datetime):
    """New file first, then the row (replacing an earlier proof); no file stays
    behind if the row is not committed; the replaced file goes after the commit."""
    name = photo_store.write(data)
    after_rollback(conn, lambda: photo_store.remove(name))
    try:
        if not _lock_open(conn, ctx.parcel.id):
            photo_store.remove(name)
            return error(410, "access_ended")
        old = conn.execute(
            text("SELECT file_name FROM parcel_photos WHERE parcel_id = :p"), {"p": ctx.parcel.id}
        ).scalar_one_or_none()
        params = {"p": ctx.parcel.id, "f": name, "c": content_type, "b": len(data),
                  "s": hashlib.sha256(data).hexdigest(), "u": ctx.user.id, "now": now}
        if old is None:
            conn.execute(text(
                "INSERT INTO parcel_photos (parcel_id, file_name, content_type, bytes, sha256, uploaded_by, "
                "created_at) VALUES (:p, :f, :c, :b, :s, :u, :now)"), params)
        else:
            conn.execute(text(
                "UPDATE parcel_photos SET file_name = :f, content_type = :c, bytes = :b, sha256 = :s, "
                "uploaded_by = :u, created_at = :now, delete_after = NULL WHERE parcel_id = :p"), params)
            after_commit(conn, lambda: photo_store.remove(old))
        audit.log(conn, "proof_photo_added", now, ctx.user.id, "delivery_partner",
                  house_id=ctx.parcel.house_id, parcel_id=ctx.parcel.id)
    except BaseException:
        photo_store.remove(name)
        raise
    return {"content_type": content_type, "bytes": len(data)}


@router.put("/parcels/{parcel_id}/proof")
async def put_proof(request: Request, ctx: OpenParcel, conn: Db, now: Now):
    """The proof photo: raw JPEG/PNG body, at most 5 MB, cleaned like house
    photos (JPEG keeps only its Orientation). Replaces an earlier one."""
    photo = await read_clean_photo(request)
    if isinstance(photo, Response):
        return photo
    content_type, cleaned = photo
    return await run_in_threadpool(_store_proof, conn, ctx, content_type, cleaned, now)


@router.get("/parcels/{parcel_id}/proof")
def get_my_proof(ctx: OpenParcel, conn: Db):
    """My own proof photo, until I complete the parcel (then 410)."""
    row = conn.execute(
        text("SELECT file_name, content_type FROM parcel_photos WHERE parcel_id = :p AND uploaded_by = :u"),
        {"p": ctx.parcel.id, "u": ctx.user.id},
    ).one_or_none()
    data = photo_store.read(row.file_name) if row else None
    if data is None:
        return error(404, "not_found")
    return Response(content=data, media_type=row.content_type, headers=PHOTO_HEADERS)


def _one_choice(body: dict, key: str, options):
    c = Check(body, {key})
    value = c.choice(key, options)
    if value is ABSENT:
        c.fail(key)
    c.done()
    return value


@router.post("/parcels/{parcel_id}/complete")
def complete(ctx: OpenParcel, body: JsonBody, conn: Db, now: Now):
    """Delivered. Needs the proof photo. Ends my access to the house at once;
    the proof photo is kept 30 days."""
    try:
        handed_to = _one_choice(body, "handed_to", HANDED_TO)
    except Invalid as exc:
        return exc.response()
    if not _lock_open(conn, ctx.parcel.id):
        return error(410, "access_ended")
    if conn.execute(text("SELECT 1 FROM parcel_photos WHERE parcel_id = :p"), {"p": ctx.parcel.id}).first() is None:
        return error(409, "proof_photo_needed")
    conn.execute(
        text("UPDATE parcels SET status = 'delivered', handed_to = CAST(:ht AS parcel_handed_to), "
             "completed_at = :now, access_ends_at = :now WHERE id = :p"),
        {"ht": handed_to, "now": now, "p": ctx.parcel.id},
    )
    conn.execute(text("UPDATE parcel_photos SET delete_after = :d WHERE parcel_id = :p"),
                 {"d": now + PROOF_KEPT, "p": ctx.parcel.id})
    audit.log(conn, "parcel_delivered", now, ctx.user.id, "delivery_partner", {"handed_to": handed_to},
              house_id=ctx.parcel.house_id, parcel_id=ctx.parcel.id)
    return {"parcel_id": str(ctx.parcel.id), "status": "delivered", "handed_to": handed_to,
            "completed_at": now.isoformat()}


@router.post("/parcels/{parcel_id}/problem")
def report_problem(ctx: OpenParcel, body: JsonBody, conn: Db, now: Now):
    """A problem (no free text). Ends my access at once; a proof photo already
    uploaded is deleted. The house's verification does not change by itself."""
    try:
        reason = _one_choice(body, "reason", PROBLEM_REASONS)
    except Invalid as exc:
        return exc.response()
    if not _lock_open(conn, ctx.parcel.id):
        return error(410, "access_ended")
    conn.execute(
        text("UPDATE parcels SET status = 'problem', problem_reason = CAST(:r AS problem_reason), "
             "access_ends_at = :now WHERE id = :p"),
        {"r": reason, "now": now, "p": ctx.parcel.id},
    )
    proofs = conn.execute(
        text("DELETE FROM parcel_photos WHERE parcel_id = :p RETURNING file_name"), {"p": ctx.parcel.id}
    ).scalars().all()
    photo_store.remove_after_commit(conn, proofs)
    audit.log(conn, "parcel_problem", now, ctx.user.id, "delivery_partner", {"reason": reason},
              house_id=ctx.parcel.house_id, parcel_id=ctx.parcel.id)
    return {"parcel_id": str(ctx.parcel.id), "status": "problem", "problem_reason": reason}
