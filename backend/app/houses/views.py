"""What a house looks like to each kind of reader (see access.py).

GPS reading points are NEVER returned: they are for the pilot team's checks.
The entrance pin is returned (5 decimals) only to the owner and to
id_and_entrance members, and only in a JSON body.
"""

from sqlalchemy import Connection, text

from app.houses.access import OWNER, sees_entrance

_DETAIL_SQL = text(
    "SELECT h.id, h.house_code, h.house_name, h.road, h.area, h.pin_code, "
    "  h.verification_status::text AS verification_status, "
    "  round(ST_Y(h.entrance_point::geometry)::numeric, 5) AS lat, "
    "  round(ST_X(h.entrance_point::geometry)::numeric, 5) AS lon, "
    "  h.entrance_note, h.landmarks, h.delivery_consent, h.calls_allowed, "
    "  h.entrance_source::text AS entrance_source, "
    "  h.inside_point IS NOT NULL AS has_inside_reading, "
    "  h.entrance_gps_point IS NOT NULL AS has_entrance_reading, h.qr_token, "
    "  EXISTS (SELECT 1 FROM house_photos p WHERE p.house_id = h.id AND p.kind = 'gate') AS gate_photo, "
    "  EXISTS (SELECT 1 FROM house_photos p WHERE p.house_id = h.id AND p.kind = 'house') AS house_photo "
    "FROM houses h WHERE h.id = :h"
)


def summary(row, access: str) -> dict:
    """The fields every reader may see (also the list item)."""
    return {
        "id": str(row.id),
        "house_code": row.house_code,
        "house_name": row.house_name,
        "address": {"road": row.road, "area": row.area, "pin": row.pin_code},
        "my_access": access,
        "verification_status": row.verification_status,
    }


def house_view(conn: Connection, house_id, access: str) -> dict:
    row = conn.execute(_DETAIL_SQL, {"h": house_id}).one()
    view = summary(row, access)
    if sees_entrance(access):
        view.update(
            entrance={"lat": float(row.lat), "lon": float(row.lon)},
            entrance_note=row.entrance_note,
            landmarks=list(row.landmarks),
            photos={"gate": row.gate_photo, "house": row.house_photo},
        )
    if access == OWNER:
        view.update(
            delivery_consent=row.delivery_consent,
            calls_allowed=row.calls_allowed,
            entrance_source=row.entrance_source,
            has_inside_reading=row.has_inside_reading,
            has_entrance_reading=row.has_entrance_reading,
            qr_token=row.qr_token,
        )
    return view
