"""/api/v1/houses: the resident's own house data (B3).

Every endpoint goes through app.houses.deps (access.py decides who sees what).
Another person's house always answers 404 {"error": "not_found"}.
Coordinates and phone numbers are never logged, never in URLs or error text.
"""

from fastapi import APIRouter
from sqlalchemy import text

from app.houses import views
from app.houses.access import access_for
from app.houses.deps import AnyAccess, Db, Resident

router = APIRouter(prefix="/houses", tags=["houses"])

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
