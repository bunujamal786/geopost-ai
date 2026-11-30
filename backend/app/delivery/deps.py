"""FastAPI dependencies for delivery endpoints (the same order everywhere):
1. signed in (401 not_signed_in), 2. an approved delivery partner (403
wrong_role), 3. the parcel is mine and for today (else 404 not_found),
4. still open (else 410 access_ended).
They run before the request body is checked, so a stranger's request gets
the same 404 whatever it sends.
"""

import datetime as dt
from dataclasses import dataclass
from typing import Annotated

from fastapi import Depends
from sqlalchemy import Connection

from app.auth.common import AuthError, get_now
from app.auth.deps import CurrentUser, SignedIn
from app.db import get_db
from app.delivery.access import OPEN, Parcel, approved_partner_id, parcel_for

Db = Annotated[Connection, Depends(get_db)]
Now = Annotated[dt.datetime, Depends(get_now)]


@dataclass(frozen=True)
class PartnerCtx:
    user: CurrentUser
    partner_id: object


@dataclass(frozen=True)
class ParcelCtx:
    parcel: Parcel
    user: CurrentUser


def delivery_partner(user: SignedIn, conn: Db) -> PartnerCtx:
    return PartnerCtx(user, approved_partner_id(conn, user))


def open_parcel(parcel_id: str, user: SignedIn, conn: Db, now: Now) -> ParcelCtx:
    parcel = parcel_for(conn, user, parcel_id, now)
    if parcel is None:
        raise AuthError(404, "not_found")
    if parcel.access != OPEN:
        raise AuthError(410, "access_ended")
    return ParcelCtx(parcel, user)


Partner = Annotated[PartnerCtx, Depends(delivery_partner)]
OpenParcel = Annotated[ParcelCtx, Depends(open_parcel)]
