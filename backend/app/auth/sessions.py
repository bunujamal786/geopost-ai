"""Sessions and one-time tickets. Tokens are opaque random strings; only their
sha256 is stored. Residents: 30 days, extended on use. Partners and admins:
12 hours, never extended.

A ticket proves a fresh OTP and is used once. Its text is "<random>.<phone>":
the phone rides inside it (POST bodies only) so /signup can create the account,
while the database keeps only sha256(ticket) and sha256 of the phone.
"""

import datetime as dt
import secrets

from sqlalchemy import Connection, text

from app.auth.common import phone_key, sha256_hex

RESIDENT_TTL = dt.timedelta(days=30)
STAFF_TTL = dt.timedelta(hours=12)
TICKET_TTL = dt.timedelta(minutes=10)


def ttl_for(role: str) -> dt.timedelta:
    return RESIDENT_TTL if role == "resident" else STAFF_TTL


def create_session(conn: Connection, user_id, role: str, now: dt.datetime) -> dict:
    token = secrets.token_urlsafe(32)
    expires = now + ttl_for(role)
    conn.execute(
        text(
            "INSERT INTO sessions (user_id, token_hash, created_at, expires_at, last_used_at) "
            "VALUES (:u, :t, :now, :exp, :now)"
        ),
        {"u": user_id, "t": sha256_hex(token), "now": now, "exp": expires},
    )
    return {"token": token, "role": role, "expires_at": expires.isoformat()}


def create_ticket(conn: Connection, user_id, phone: str, purpose: str, now: dt.datetime) -> str:
    ticket = f"{secrets.token_urlsafe(32)}.{phone}"
    phone_hash = phone_key(phone)
    conn.execute(
        text(
            "INSERT INTO auth_tickets (user_id, phone_hash, purpose, ticket_hash, created_at, expires_at) "
            "VALUES (:u, :p, CAST(:pu AS ticket_purpose), :t, :now, :exp)"
        ),
        {"u": user_id, "p": phone_hash, "pu": purpose, "t": sha256_hex(ticket),
         "now": now, "exp": now + TICKET_TTL},
    )
    return ticket


def use_ticket(conn: Connection, ticket: object, purpose: str, now: dt.datetime):
    """Mark a valid ticket used and return (user_id, phone), or None."""
    if not isinstance(ticket, str) or not ticket or len(ticket) > 200 or "." not in ticket:
        return None
    phone = ticket.rpartition(".")[2]
    row = conn.execute(
        text(
            "UPDATE auth_tickets SET used_at = :now WHERE ticket_hash = :t "
            "AND purpose = CAST(:pu AS ticket_purpose) AND used_at IS NULL AND expires_at > :now "
            "RETURNING user_id, phone_hash"
        ),
        {"now": now, "t": sha256_hex(ticket), "pu": purpose},
    ).one_or_none()
    if row is None or row.phone_hash != phone_key(phone):
        return None
    return row.user_id, phone
