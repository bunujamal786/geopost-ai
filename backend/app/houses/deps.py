"""FastAPI dependencies for house endpoints.

Order matters and is the same everywhere:
1. signed in (401 not_signed_in), 2. a resident (403 wrong_role),
3. allowed to see this house (else 404 not_found, never 403),
4. for changes: the owner (403 owner_only: a member already knows the house).
These run BEFORE the request body is read or checked, so a stranger gets the
same 404 whatever they send.
"""

import uuid
from dataclasses import dataclass
from typing import Annotated

from fastapi import Depends
from sqlalchemy import Connection

from app.auth.common import AuthError
from app.auth.deps import CurrentUser, require_role
from app.db import get_db
from app.houses.access import OWNER, access_for, parse_id

Db = Annotated[Connection, Depends(get_db)]
Resident = Annotated[CurrentUser, Depends(require_role("resident"))]


@dataclass(frozen=True)
class HouseCtx:
    id: uuid.UUID
    access: str
    user: CurrentUser


def house_ctx(house_id: str, user: Resident, conn: Db) -> HouseCtx:
    access = access_for(conn, user.id, house_id)
    if access is None:
        raise AuthError(404, "not_found")
    return HouseCtx(parse_id(house_id), access, user)


def owner_ctx(ctx: Annotated[HouseCtx, Depends(house_ctx)]) -> HouseCtx:
    if ctx.access != OWNER:
        raise AuthError(403, "owner_only")
    return ctx


AnyAccess = Annotated[HouseCtx, Depends(house_ctx)]
OwnerOnly = Annotated[HouseCtx, Depends(owner_ctx)]
