"""Who may see a house: the ONE place that decides it.

access_for(conn, user_id, house_id) returns
  "owner"            houses.owner_user_id is the user: sees and changes everything;
  "id_and_entrance"  a linked household row with id_and_entrance (or an old
                     `full` row): House ID, name, address, entrance, note,
                     landmarks, photos; cannot change anything;
  "id_only"          a linked household row with id_only: House ID, name, address;
  None               anyone else, and any house that does not exist. Endpoints
                     answer 404 not_found for None, so the API never reveals
                     that someone else's house exists.

A member "sees" a house only when their household row has user_id set.
"""

import uuid

from sqlalchemy import Connection, text

OWNER, ID_AND_ENTRANCE, ID_ONLY = "owner", "id_and_entrance", "id_only"

_SQL = text(
    "SELECT h.owner_user_id = :u AS is_owner, "
    "  ARRAY(SELECT m.access_level::text FROM household_members m "
    "        WHERE m.house_id = h.id AND m.user_id = :u) AS levels "
    "FROM houses h WHERE h.id = :h"
)


def parse_id(value: object) -> uuid.UUID | None:
    """A UUID from a URL part, or None (a malformed id is nobody's house)."""
    if isinstance(value, uuid.UUID):
        return value
    if not isinstance(value, str) or len(value) != 36:
        return None
    try:
        return uuid.UUID(value)
    except ValueError:
        return None


def access_for(conn: Connection, user_id, house_id) -> str | None:
    hid = parse_id(house_id)
    if hid is None or user_id is None:
        return None
    row = conn.execute(_SQL, {"u": user_id, "h": hid}).one_or_none()
    if row is None:
        return None
    if row.is_owner:
        return OWNER
    levels = set(row.levels or ())
    if levels & {"id_and_entrance", "full"}:  # `full` is treated as id_and_entrance
        return ID_AND_ENTRANCE
    if "id_only" in levels:
        return ID_ONLY
    return None


def sees_entrance(access: str | None) -> bool:
    return access in (OWNER, ID_AND_ENTRANCE)
