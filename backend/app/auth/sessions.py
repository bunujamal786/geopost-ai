"""Sessions and one-time tickets. Tokens are opaque random strings; only their
sha256 is stored. Residents: 30 days, extended on use. Partners and admins:
12 hours, never extended.

A ticket proves a fresh OTP and is used once. Its text is pure random and holds
no phone number. The database keeps sha256(ticket) and, on the ticket row, the
phone that /signup needs. The row is deleted when the ticket is used and when it
expires (at most 10 minutes).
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
    ticket = secrets.token_urlsafe(32)
    conn.execute(
        text(
            "INSERT INTO auth_tickets (user_id, phone_hash, phone_e164, purpose, ticket_hash, "
            "created_at, expires_at) VALUES (:u, :p, :phone, CAST(:pu AS ticket_purpose), :t, :now, :exp)"
        ),
        {"u": user_id, "p": phone_key(phone), "phone": phone, "pu": purpose,
         "t": sha256_hex(ticket), "now": now, "exp": now + TICKET_TTL},
    )
    return ticket


def use_ticket(conn: Connection, ticket: object, purpose: str, now: dt.datetime):
    """Use a valid ticket: delete its row and return (user_id, phone), or None."""
    if not isinstance(ticket, str) or not ticket or len(ticket) > 200:
        return None
    row = conn.execute(
        text(
            "DELETE FROM auth_tickets WHERE ticket_hash = :t "
            "AND purpose = CAST(:pu AS ticket_purpose) AND expires_at > :now "
            "RETURNING user_id, phone_e164"
        ),
        {"now": now, "t": sha256_hex(ticket), "pu": purpose},
    ).one_or_none()
    return (row.user_id, row.phone_e164) if row else None


def cleanup_tickets(conn: Connection, now: dt.datetime) -> None:
    """Expired tickets (and the phone on them) are removed."""
    conn.execute(text("DELETE FROM auth_tickets WHERE expires_at <= :now"), {"now": now})
