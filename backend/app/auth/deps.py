"""Who is calling: `current_user` and `require_role(*roles)`.

A token is accepted only if its session exists, is not revoked, has not
expired, and the user may still sign in (active; partners only while approved).
Resident sessions are extended on use; partner and admin sessions are not.
"""

import datetime as dt
from dataclasses import dataclass
from typing import Annotated

from fastapi import Depends, Request
from sqlalchemy import Connection, text

from app.auth import users
from app.auth.common import AuthError, get_now, sha256_hex
from app.auth.sessions import RESIDENT_TTL
from app.db import get_db


@dataclass(frozen=True)
class CurrentUser:
    id: object
    role: str
    display_name: str | None
    phone: str | None
    session_id: object
    password_hash: str | None


def _bearer(request: Request) -> str | None:
    value = request.headers.get("authorization", "")
    scheme, _, token = value.partition(" ")
    if scheme.lower() != "bearer" or not token or len(token) > 200:
        return None
    return token.strip()


def current_user(
    request: Request,
    conn: Annotated[Connection, Depends(get_db)],
    now: Annotated[dt.datetime, Depends(get_now)],
) -> CurrentUser:
    token = _bearer(request)
    if token is None:
        raise AuthError(401, "not_signed_in")
    session = conn.execute(
        text(
            "SELECT id, user_id FROM sessions WHERE token_hash = :t "
            "AND revoked_at IS NULL AND expires_at > :now"
        ),
        {"t": sha256_hex(token), "now": now},
    ).one_or_none()
    if session is None:
        raise AuthError(401, "not_signed_in")
    user = users.by_id(conn, session.user_id)
    if not users.can_sign_in(user):
        raise AuthError(401, "not_signed_in")
    if user.role == "resident":
        conn.execute(
            text("UPDATE sessions SET last_used_at = :now, expires_at = :exp WHERE id = :i"),
            {"now": now, "exp": now + RESIDENT_TTL, "i": session.id},
        )
    else:
        conn.execute(text("UPDATE sessions SET last_used_at = :now WHERE id = :i"), {"now": now, "i": session.id})
    return CurrentUser(user.id, user.role, user.display_name, user.phone_e164, session.id, user.password_hash)


SignedIn = Annotated[CurrentUser, Depends(current_user)]


def require_role(*roles: str):
    def _check(user: SignedIn) -> CurrentUser:
        if user.role not in roles:
            raise AuthError(403, "wrong_role")
        return user

    return _check
