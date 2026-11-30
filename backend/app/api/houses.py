"""/api/v1/houses: the resident's own house data (B3).

Every endpoint goes through app.houses.deps (access.py decides who sees what).
Another person's house always answers 404 {"error": "not_found"}.
Coordinates and phone numbers are never logged, never in URLs or error text.
"""

import datetime as dt
import hashlib
import logging
from typing import Annotated, Any

from fastapi import APIRouter, Body, Depends, Request, Response
from sqlalchemy import Connection, text
from starlette.concurrency import run_in_threadpool

from app.auth import audit, passwords
from app.auth.common import Utf8JSONResponse, error, get_now, last4, valid_phone
from app.config import get_settings
from app.db import after_commit, after_rollback
from app.houses import codes, photo_clean, photo_store, views
from app.houses.access import ID_ONLY, OWNER, access_for, parse_id, sees_entrance
from app.houses.deps import AnyAccess, Db, OwnerOnly, Resident
from app.houses.rules import ABSENT, SOURCES, Check, Invalid, point_wkt

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/houses", tags=["houses"])

Now = Annotated[dt.datetime, Depends(get_now)]
JsonBody = Annotated[dict[str, Any], Body()]

MAX_HOUSES = 5
DETAIL_FIELDS = {  # key -> (min, max) characters; pin_code has its own rule
    "house_name": (1, 60), "road": (1, 80), "area": (1, 80),
}
READINGS = {"inside_reading": "inside", "entrance_reading": "entrance_gps"}
REGISTER_KEYS = {
    "house_name", "road", "area", "pin_code", "entrance", "entrance_source", "entrance_note",
    "landmarks", "inside_reading", "entrance_reading", "delivery_consent", "calls_allowed",
}
EDIT_DETAIL_KEYS = {"house_name", "road", "area", "pin_code", "entrance_note"}
EDIT_ENTRANCE_KEYS = {"entrance", "entrance_source", "inside_reading", "entrance_reading"}

_LIST_SQL = text(
    "SELECT h.id, h.house_code, h.house_name, h.road, h.area, h.pin_code, "
    "  h.verification_status::text AS verification_status "
    "FROM houses h WHERE h.owner_user_id = :u "
    "  OR EXISTS (SELECT 1 FROM household_members m WHERE m.house_id = h.id AND m.user_id = :u) "
    "ORDER BY h.created_at, h.house_code"
)


@router.get("")
def list_houses(user: Resident, conn: Db):
    """Houses I own plus houses where I am a linked member. No points."""
    items = []
    for row in conn.execute(_LIST_SQL, {"u": user.id}).all():
        access = access_for(conn, user.id, row.id)
        if access is not None:
            items.append(views.summary(row, access))
    return {"houses": items}


@router.get("/{house_id}")
def get_house(ctx: AnyAccess, conn: Db):
    return views.house_view(conn, ctx.id, ctx.access)


# --- register and edit (item 4) ---------------------------------------------------

def _reading_params(prefix: str, reading) -> dict:
    if reading is None:
        return {f"{prefix}_pt": None, f"{prefix}_acc": None, f"{prefix}_at": None}
    return {
        f"{prefix}_pt": point_wkt(reading["lat"], reading["lon"]),
        f"{prefix}_acc": reading["accuracy_m"],
        f"{prefix}_at": reading["captured_at"],
    }


def _reading_sql(prefix: str) -> str:
    return (
        f"{prefix}_point = ST_GeogFromText(:{prefix}_pt), "
        f"{prefix}_accuracy_m = :{prefix}_acc, {prefix}_captured_at = :{prefix}_at"
    )


@router.post("", status_code=201)
def register_house(body: JsonBody, user: Resident, conn: Db, now: Now):
    """Register a house: pending verification, new House ID and QR token."""
    c = Check(body, REGISTER_KEYS)
    details = {k: c.text(k, lo, hi) for k, (lo, hi) in DETAIL_FIELDS.items()}
    pin = c.pin()
    entrance = c.point("entrance")
    source = c.choice("entrance_source", SOURCES, default="resident_confirmed")
    note = c.text("entrance_note", 0, 200, required=False, multiline=True)
    landmarks = c.landmarks()
    readings = {k: c.reading(k, now) for k in READINGS}
    consent, calls = c.boolean("delivery_consent"), c.boolean("calls_allowed")
    try:
        c.done()
    except Invalid as exc:
        return exc.response()

    owned = conn.execute(text("SELECT count(*) FROM houses WHERE owner_user_id = :u"), {"u": user.id}).scalar_one()
    if owned >= MAX_HOUSES:
        return error(409, "too_many_houses")

    params = {
        **details, "pin": pin, "owner": user.id, "code": codes.new_house_code(conn),
        "pt": point_wkt(*entrance), "source": source,
        "note": None if note is ABSENT else note,
        "lm": [] if landmarks is ABSENT else landmarks,
        "consent": consent, "calls": calls, "now": now,
    }
    for key, prefix in READINGS.items():
        params.update(_reading_params(prefix, None if readings[key] is ABSENT else readings[key]))
    house_id = conn.execute(
        text(
            "INSERT INTO houses (house_code, owner_user_id, house_name, road, area, pin_code, "
            "entrance_point, entrance_source, entrance_note, landmarks, verification_status, "
            "delivery_consent, delivery_consent_changed_at, calls_allowed, calls_allowed_changed_at, "
            "inside_point, inside_accuracy_m, inside_captured_at, "
            "entrance_gps_point, entrance_gps_accuracy_m, entrance_gps_captured_at) "
            "VALUES (:code, :owner, :house_name, :road, :area, :pin, ST_GeogFromText(:pt), "
            "CAST(:source AS entrance_source), :note, :lm, 'pending', :consent, :now, :calls, :now, "
            "ST_GeogFromText(:inside_pt), :inside_acc, :inside_at, "
            "ST_GeogFromText(:entrance_gps_pt), :entrance_gps_acc, :entrance_gps_at) RETURNING id"
        ),
        params,
    ).scalar_one()
    conn.execute(
        text(
            "INSERT INTO household_members (house_id, user_id, name, relationship, access_level, phone_last4) "
            "VALUES (:h, :u, :n, 'owner', 'full', :l4)"
        ),
        {"h": house_id, "u": user.id, "n": (user.display_name or "Owner").strip()[:60] or "Owner",
         "l4": last4(user.phone)},
    )
    audit.log(conn, "house_registered", now, user.id, user.role, house_id=house_id, details={
        "entrance_source": source,
        "inside_reading": readings["inside_reading"] not in (ABSENT, None),
        "entrance_reading": readings["entrance_reading"] not in (ABSENT, None),
    })
    return Utf8JSONResponse(status_code=201, content=views.house_view(conn, house_id, OWNER))


def _edit_details(c: Check, house_id) -> dict:
    sets, params, changed = [], {"h": house_id}, []
    for key, (lo, hi) in DETAIL_FIELDS.items():
        if c.has(key):
            params[key] = c.text(key, lo, hi)
            sets.append(f"{key} = :{key}")
            changed.append(key)
    if c.has("pin_code"):
        params["pin_code"] = c.pin()
        sets.append("pin_code = :pin_code")
        changed.append("pin_code")
    if c.has("entrance_note"):
        params["entrance_note"] = c.text("entrance_note", 0, 200, required=False, multiline=True)
        sets.append("entrance_note = :entrance_note")
        changed.append("entrance_note")
    return {"sets": sets, "params": params, "changed": changed}


def _edit_entrance(c: Check, now: dt.datetime) -> dict:
    sets, params = [], {}
    if not c.has("entrance"):
        if any(c.has(k) for k in EDIT_ENTRANCE_KEYS):
            c.fail("entrance")  # source and readings only come with a new pin
        return {"sets": sets, "params": params, "source": None}
    entrance = c.point("entrance")
    # A hand-placed pin is never a GPS reading: no source sent = resident_confirmed.
    source = c.choice("entrance_source", SOURCES, default="resident_confirmed")
    if entrance is not None:
        params.update(pt=point_wkt(*entrance), source=source)
    sets += ["entrance_point = ST_GeogFromText(:pt)", "entrance_source = CAST(:source AS entrance_source)"]
    for key, prefix in READINGS.items():
        reading = c.reading(key, now)
        if reading is not ABSENT:  # null clears the reading, a reading replaces it
            params.update(_reading_params(prefix, reading))
            sets.append(_reading_sql(prefix))
    return {"sets": sets, "params": params, "source": source}


@router.patch("/{house_id}")
def edit_house(ctx: OwnerOnly, body: JsonBody, conn: Db, now: Now):
    """Owner edits details and/or moves the entrance. Any change -> pending.
    The House ID and QR token never change."""
    if not body:
        return error(422, "invalid_request")
    c = Check(body, EDIT_DETAIL_KEYS | EDIT_ENTRANCE_KEYS)
    details = _edit_details(c, ctx.id)
    entrance = _edit_entrance(c, now)
    try:
        c.done()
    except Invalid as exc:
        return exc.response()

    sets = details["sets"] + entrance["sets"] + ["verification_status = 'pending'"]
    conn.execute(
        text(f"UPDATE houses SET {', '.join(sets)} WHERE id = :h"),  # column names are fixed above
        {**details["params"], **entrance["params"], "h": ctx.id},
    )
    user = ctx.user
    if details["changed"]:
        audit.log(conn, "house_details_changed", now, user.id, user.role, house_id=ctx.id,
                  details={"fields": sorted(details["changed"])})
    if entrance["source"] is not None:
        audit.log(conn, "entrance_moved", now, user.id, user.role, house_id=ctx.id,
                  details={"entrance_source": entrance["source"]})
    return views.house_view(conn, ctx.id, OWNER)


# --- landmarks and the two choices (item 5) ----------------------------------------

@router.put("/{house_id}/landmarks")
def set_landmarks(ctx: OwnerOnly, body: JsonBody, conn: Db, now: Now):
    """Replace the landmark list (max 6, 1-40 characters, no duplicates ignoring case)."""
    c = Check(body, {"landmarks"})
    landmarks = c.landmarks(required=True)
    try:
        c.done()
    except Invalid as exc:
        return exc.response()
    conn.execute(text("UPDATE houses SET landmarks = :lm WHERE id = :h"), {"lm": landmarks, "h": ctx.id})
    audit.log(conn, "landmarks_changed", now, ctx.user.id, ctx.user.role, house_id=ctx.id,
              details={"count": len(landmarks)})  # never the text
    return views.house_view(conn, ctx.id, OWNER)


CHOICES = ("delivery_consent", "calls_allowed")


@router.put("/{house_id}/choices")
def set_choices(ctx: OwnerOnly, body: JsonBody, conn: Db, now: Now):
    """Delivery-partner access and calls. *_changed_at moves only when a value changes."""
    c = Check(body, set(CHOICES))
    values = {k: c.boolean(k, required=False) for k in CHOICES}
    values = {k: v for k, v in values.items() if v is not ABSENT}
    if not values:
        c.fail("choices")
    try:
        c.done()
    except Invalid as exc:
        return exc.response()
    current = conn.execute(
        text("SELECT delivery_consent, calls_allowed FROM houses WHERE id = :h FOR UPDATE"), {"h": ctx.id}
    ).one()._asdict()
    for key, value in values.items():
        if current[key] == value:
            continue
        conn.execute(  # key is one of the two fixed column names
            text(f"UPDATE houses SET {key} = :v, {key}_changed_at = :now WHERE id = :h"),
            {"v": value, "now": now, "h": ctx.id},
        )
        audit.log(conn, f"{key}_changed", now, ctx.user.id, ctx.user.role, house_id=ctx.id,
                  details={"value": value})
    return views.house_view(conn, ctx.id, OWNER)


# --- household members (item 6) ----------------------------------------------------

MAX_MEMBERS = 10  # the owner row included
RELATIONSHIPS = ("spouse", "parent", "child", "tenant", "other")  # never "owner" through the API
ACCESS_LEVELS = ("id_only", "id_and_entrance")  # "full" is refused (invalid_access)
MEMBER_KEYS = {"name", "relationship", "access", "mobile"}
OWNER_ROW_FIXED = {"relationship", "access", "mobile"}

_MEMBERS_SQL = (
    "SELECT id, name, relationship::text AS relationship, access_level::text AS access, phone_last4, "
    "  user_id IS NOT NULL AS linked FROM household_members WHERE house_id = :h "
)


def _member_item(row) -> dict:
    is_owner = row.relationship == "owner"
    return {
        "id": str(row.id),
        "name": row.name,
        "relationship": row.relationship,
        # An old `full` row on a member is shown (and treated) as id_and_entrance.
        "access": "full" if is_owner else ("id_only" if row.access == "id_only" else "id_and_entrance"),
        "phone_last4": row.phone_last4,
        "status": "invited" if row.phone_last4 and not row.linked else "active",
        "is_owner": is_owner,
    }


def _member(conn, house_id, member_id):
    mid = parse_id(member_id)
    if mid is None:
        return None
    return conn.execute(text(_MEMBERS_SQL + "AND id = :m"), {"h": house_id, "m": mid}).one_or_none()


def _mobile_last4(c: Check):
    """Only the last 4 digits of a valid app number are ever kept."""
    value = c.body.get("mobile", ABSENT)
    if value is ABSENT or value is None:
        return value
    if not valid_phone(value, get_settings().app_env):
        c.fail("mobile")
        return None
    return last4(value)


def _check_member(c: Check, *, required: bool):
    """(name, relationship, access, last4) from the body; ABSENT where not sent."""
    # A name that is sent must be valid (PATCH too); only a missing one is kept.
    name = c.text("name", 1, 60) if required or c.has("name") else ABSENT
    relationship = c.choice("relationship", RELATIONSHIPS)
    if required and relationship is ABSENT:
        c.fail("relationship")
    access = c.choice("access", ACCESS_LEVELS)
    if required and access is ABSENT:
        c.fail("access")
    return name, relationship, access, _mobile_last4(c)


@router.get("/{house_id}/members")
def list_members(ctx: AnyAccess, conn: Db):
    """Owner and linked members. id_only members see names and relationships only."""
    rows = conn.execute(
        text(_MEMBERS_SQL + "ORDER BY relationship = 'owner' DESC, created_at, name"), {"h": ctx.id}
    ).all()
    items = [_member_item(r) for r in rows]
    if ctx.access == ID_ONLY:
        items = [{"name": i["name"], "relationship": i["relationship"]} for i in items]
    return {"members": items}


@router.post("/{house_id}/members", status_code=201)
def add_member(ctx: OwnerOnly, body: JsonBody, conn: Db, now: Now):
    if body.get("access") == "full":
        return error(422, "invalid_access")
    c = Check(body, MEMBER_KEYS)
    name, relationship, access, l4 = _check_member(c, required=True)
    try:
        c.done()
    except Invalid as exc:
        return exc.response()
    count = conn.execute(
        text("SELECT count(*) FROM household_members WHERE house_id = :h"), {"h": ctx.id}
    ).scalar_one()
    if count >= MAX_MEMBERS:
        return error(409, "too_many_members")
    member_id = conn.execute(
        text(
            "INSERT INTO household_members (house_id, name, relationship, access_level, phone_last4) "
            "VALUES (:h, :n, CAST(:r AS member_relationship), CAST(:a AS member_access), :l4) RETURNING id"
        ),
        {"h": ctx.id, "n": name, "r": relationship, "a": access, "l4": None if l4 is ABSENT else l4},
    ).scalar_one()
    audit.log(conn, "member_added", now, ctx.user.id, ctx.user.role, house_id=ctx.id,
              details={"member_id": str(member_id)})  # no name, no digits
    return Utf8JSONResponse(status_code=201, content=_member_item(_member(conn, ctx.id, member_id)))


@router.patch("/{house_id}/members/{member_id}")
def change_member(ctx: OwnerOnly, member_id: str, body: JsonBody, conn: Db, now: Now):
    row = _member(conn, ctx.id, member_id)
    if row is None:
        return error(404, "not_found")
    if not body:
        return error(422, "invalid_request")
    if row.relationship == "owner" and OWNER_ROW_FIXED & set(body):
        return error(409, "owner_row")  # the owner's relationship, access and number stay
    if body.get("access") == "full":
        return error(422, "invalid_access")
    c = Check(body, MEMBER_KEYS)
    name, relationship, access, l4 = _check_member(c, required=False)
    try:
        c.done()
    except Invalid as exc:
        return exc.response()
    sets, params = [], {"m": row.id}
    for column, value, cast in (("name", name, None), ("relationship", relationship, "member_relationship"),
                                ("access_level", access, "member_access"), ("phone_last4", l4, None)):
        if value is not ABSENT:
            sets.append(f"{column} = " + (f"CAST(:{column} AS {cast})" if cast else f":{column}"))
            params[column] = value
    conn.execute(text(f"UPDATE household_members SET {', '.join(sets)} WHERE id = :m"), params)
    audit.log(conn, "member_changed", now, ctx.user.id, ctx.user.role, house_id=ctx.id,
              details={"member_id": str(row.id), "fields": sorted(body)})
    return _member_item(_member(conn, ctx.id, row.id))


@router.delete("/{house_id}/members/{member_id}", status_code=204)
def remove_member(ctx: OwnerOnly, member_id: str, conn: Db, now: Now):
    row = _member(conn, ctx.id, member_id)
    if row is None:
        return error(404, "not_found")
    if row.relationship == "owner":
        return error(409, "owner_row")
    conn.execute(text("DELETE FROM household_members WHERE id = :m"), {"m": row.id})
    audit.log(conn, "member_removed", now, ctx.user.id, ctx.user.role, house_id=ctx.id,
              details={"member_id": str(row.id)})
    return Response(status_code=204)


# --- photos (item 7) --------------------------------------------------------------

MAX_PHOTO_BYTES = 5 * 1024 * 1024
PHOTO_KINDS = ("gate", "house")
PHOTO_TYPES = (photo_clean.JPEG, photo_clean.PNG)
PHOTO_HEADERS = {"Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff"}


def _store_photo(conn: Connection, ctx, kind: str, content_type: str, data: bytes, now: dt.datetime):
    """New file first, then the row; no file stays behind if the row is not committed.
    The replaced file is removed only after the commit."""
    name = photo_store.write(data)
    after_rollback(conn, lambda: photo_store.remove(name))
    try:
        old = conn.execute(
            text("SELECT file_name FROM house_photos WHERE house_id = :h AND kind = CAST(:k AS photo_kind) "
                 "FOR UPDATE"), {"h": ctx.id, "k": kind},
        ).scalar_one_or_none()
        params = {"h": ctx.id, "k": kind, "f": name, "c": content_type, "b": len(data),
                  "s": hashlib.sha256(data).hexdigest(), "u": ctx.user.id, "now": now}
        if old is None:
            conn.execute(text(
                "INSERT INTO house_photos (house_id, kind, file_name, content_type, bytes, sha256, "
                "uploaded_by, created_at) VALUES (:h, CAST(:k AS photo_kind), :f, :c, :b, :s, :u, :now)"
            ), params)
        else:
            conn.execute(text(
                "UPDATE house_photos SET file_name = :f, content_type = :c, bytes = :b, sha256 = :s, "
                "uploaded_by = :u, created_at = :now WHERE house_id = :h AND kind = CAST(:k AS photo_kind)"
            ), params)
            after_commit(conn, lambda: photo_store.remove(old))
        audit.log(conn, "photo_added", now, ctx.user.id, ctx.user.role, house_id=ctx.id,
                  details={"kind": kind})
    except BaseException:
        photo_store.remove(name)
        raise
    return {"kind": kind, "content_type": content_type, "bytes": len(data)}


async def read_clean_photo(request: Request) -> tuple[str, bytes] | Response:
    """The raw JPEG/PNG request body (no multipart), at most 5 MB, cleaned of
    metadata (B3; JPEG keeps only its Orientation, B4). Returns (content type,
    cleaned bytes) or the error answer. Shared by house and proof photos."""
    content_type = request.headers.get("content-type", "").split(";")[0].strip().lower()
    if content_type not in PHOTO_TYPES:
        return error(415, "unsupported_photo")
    declared = request.headers.get("content-length", "")
    if declared.isdigit() and int(declared) > MAX_PHOTO_BYTES:
        return error(413, "photo_too_large")  # nothing read
    try:
        data = await photo_store.read_capped(request.stream(), MAX_PHOTO_BYTES)
    except photo_store.TooLarge:
        return error(413, "photo_too_large")  # reading stopped at the cap
    try:
        cleaned = await run_in_threadpool(photo_clean.clean, content_type, data)
    except photo_clean.UnsupportedPhoto:
        return error(415, "unsupported_photo")
    return content_type, cleaned


@router.put("/{house_id}/photos/{kind}")
async def put_photo(kind: str, request: Request, ctx: OwnerOnly, conn: Db, now: Now):
    """Body = the raw JPEG or PNG bytes (no multipart), at most 5 MB.
    Metadata is removed again on the server before anything is stored."""
    if kind not in PHOTO_KINDS:
        return error(404, "not_found")
    photo = await read_clean_photo(request)
    if isinstance(photo, Response):
        return photo
    content_type, cleaned = photo
    return await run_in_threadpool(_store_photo, conn, ctx, kind, content_type, cleaned, now)


@router.get("/{house_id}/photos/{kind}")
def get_photo(kind: str, ctx: AnyAccess, conn: Db):
    """Owner and id_and_entrance members only (id_only members get 404)."""
    if kind not in PHOTO_KINDS or not sees_entrance(ctx.access):
        return error(404, "not_found")
    row = conn.execute(
        text("SELECT file_name, content_type FROM house_photos WHERE house_id = :h "
             "AND kind = CAST(:k AS photo_kind)"), {"h": ctx.id, "k": kind},
    ).one_or_none()
    data = photo_store.read(row.file_name) if row else None
    if data is None:
        if row:
            logger.warning("photo file missing (run clean-photos)")
        return error(404, "not_found")
    return Response(content=data, media_type=row.content_type, headers=PHOTO_HEADERS)


@router.delete("/{house_id}/photos/{kind}", status_code=204)
def delete_photo(kind: str, ctx: OwnerOnly, conn: Db, now: Now):
    if kind not in PHOTO_KINDS:
        return error(404, "not_found")
    name = conn.execute(
        text("DELETE FROM house_photos WHERE house_id = :h AND kind = CAST(:k AS photo_kind) "
             "RETURNING file_name"), {"h": ctx.id, "k": kind},
    ).scalar_one_or_none()
    if name is None:
        return error(404, "not_found")
    audit.log(conn, "photo_removed", now, ctx.user.id, ctx.user.role, house_id=ctx.id, details={"kind": kind})
    after_commit(conn, lambda: photo_store.remove(name))
    return Response(status_code=204)


# --- delete a house (item 8) ---------------------------------------------------------

@router.delete("/{house_id}", status_code=204)
def delete_house(ctx: OwnerOnly, body: JsonBody, conn: Db, now: Now):
    """Owner, with their password (the same check as DELETE /me). Members, parcels
    and photo rows go by cascade; the photo files go after the commit."""
    c = Check(body, {"password"})
    password = body.get("password")
    if not isinstance(password, str) or not password:
        c.fail("password")
    try:
        c.done()
    except Invalid as exc:
        return exc.response()
    if not passwords.verify_password(ctx.user.password_hash, password):
        return error(400, "wrong_current_password")
    photo_files = conn.execute(
        text("SELECT file_name FROM house_photos WHERE house_id = :h UNION ALL "
             "SELECT f.file_name FROM parcel_photos f JOIN parcels p ON p.id = f.parcel_id "
             "WHERE p.house_id = :h"), {"h": ctx.id}  # proof photos (B4) go by cascade too
    ).scalars().all()
    conn.execute(text("DELETE FROM houses WHERE id = :h"), {"h": ctx.id})
    # Logged after the delete, so the row keeps no link to the deleted house (as in B2).
    audit.log(conn, "house_deleted", now, ctx.user.id, ctx.user.role)
    photo_store.remove_after_commit(conn, photo_files)
    return Response(status_code=204)


# --- the owner's view of a proof photo (B4 item 8) ------------------------------------

@router.get("/{house_id}/parcels/{parcel_id}/proof")
def get_proof(parcel_id: str, ctx: OwnerOnly, conn: Db, now: Now):
    """The delivery proof photo of a parcel to this house, for the owner only,
    until it expires (30 days after completion)."""
    pid = parse_id(parcel_id)
    row = None if pid is None else conn.execute(
        text("SELECT f.file_name, f.content_type FROM parcel_photos f JOIN parcels p ON p.id = f.parcel_id "
             "WHERE p.id = :p AND p.house_id = :h AND (f.delete_after IS NULL OR f.delete_after > :now)"),
        {"p": pid, "h": ctx.id, "now": now},
    ).one_or_none()
    data = photo_store.read(row.file_name) if row else None
    if data is None:
        if row:
            logger.warning("photo file missing (run clean-photos)")
        return error(404, "not_found")
    return Response(content=data, media_type=row.content_type, headers=PHOTO_HEADERS)


# --- the resident's access activity (B4 item 9) ----------------------------------------

PARTNER_ACTIVITY = ("entrance_viewed", "photo_viewed", "navigation_started", "call_requested",
                    "parcel_delivered", "parcel_problem")
HOUSE_ACTIVITY = ("house_registered", "house_details_changed", "entrance_moved", "landmarks_changed",
                  "delivery_consent_changed", "calls_allowed_changed", "member_added", "member_changed",
                  "member_removed", "photo_added", "photo_removed", "house_verification_changed")
SAFE_DETAILS = ("kind", "handed_to", "reason", "value", "status", "count")  # never points, numbers, names
MAX_ACTIVITY = 500

_ACTIVITY_SQL = text(
    "SELECT l.action, l.at, l.actor_user_id, l.actor_role::text AS actor_role, l.parcel_id, l.details, "
    "  u.display_name, dp.hub_name "
    "FROM access_log l LEFT JOIN users u ON u.id = l.actor_user_id "
    "LEFT JOIN delivery_partners dp ON dp.user_id = l.actor_user_id "
    "WHERE l.house_id = :h AND l.at >= :since AND l.action = ANY(:actions) "
    "ORDER BY l.at DESC, l.id DESC LIMIT :n"
)


def _who(row, me) -> str:
    """"<first name> · <hub>" for a partner, "You", or "Pilot team". Never a phone number."""
    if row.actor_role == "delivery_partner":
        first = (row.display_name or "").split()
        if row.actor_user_id is None or not first:
            return "Delivery partner"  # the partner's account was deleted
        return f"{first[0]} · {row.hub_name}" if row.hub_name else first[0]
    if row.actor_user_id is not None and row.actor_user_id == me:
        return "You"
    if row.actor_role == "resident":
        return "Resident"
    return "Pilot team"  # the server console (actor NULL) or an admin


@router.get("/{house_id}/activity")
def house_activity(ctx: OwnerOnly, conn: Db, now: Now, days: str = "30"):
    """Who looked at or used this house's data in the last 1-90 days, newest first."""
    if not (days.isdigit() and 1 <= int(days) <= 90):
        return error(422, "invalid_request", fields=["days"])
    rows = conn.execute(_ACTIVITY_SQL, {
        "h": ctx.id, "since": now - dt.timedelta(days=int(days)),
        "actions": list(PARTNER_ACTIVITY + HOUSE_ACTIVITY), "n": MAX_ACTIVITY,
    }).all()
    items = []
    for r in rows:
        item = {"kind": r.action, "at": r.at.isoformat(), "who": _who(r, ctx.user.id),
                "details": {k: r.details[k] for k in SAFE_DETAILS if k in (r.details or {})}}
        if r.parcel_id is not None and r.action in PARTNER_ACTIVITY:
            item["parcel_id"] = str(r.parcel_id)  # e.g. to open the proof photo of a delivery
        items.append(item)
    return {"activity": items}
