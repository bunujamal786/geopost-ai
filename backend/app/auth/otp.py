"""One-time codes: 6 digits, 5 minutes, single use, newest only, 5 wrong tries.

Codes are stored as a salted sha256 and compared with hmac.compare_digest.
The ONLY place a code is ever written out is DevLogOtpSender (APP_ENV=dev).
"""

import datetime as dt
import hashlib
import hmac
import logging
import secrets
from typing import Protocol

from sqlalchemy import Connection, text

from app.auth.common import masked
from app.config import Settings

logger = logging.getLogger("geopost.otp")

CODE_TTL = dt.timedelta(minutes=5)
MAX_WRONG_TRIES = 5
PURPOSES = ("signup", "login", "reset", "setup")


class OtpSender(Protocol):
    def send(self, phone: str, purpose: str, code: str) -> None: ...


class DevLogOtpSender:
    """Dev only: writes the code to the server log (last 4 digits of the phone only)."""

    def send(self, phone: str, purpose: str, code: str) -> None:
        logger.warning("DEV OTP for %s (%s): %s", masked(phone), purpose, code)


def sender_for(settings: Settings) -> OtpSender | None:
    """The SMS provider is the owner's later decision: outside dev there is none yet."""
    return DevLogOtpSender() if settings.app_env == "dev" else None


def _code_hash(salt: str, code: str) -> str:
    return hashlib.sha256(f"{salt}:{code}".encode()).hexdigest()


def new_code() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def store_code(conn: Connection, phone_hash: str, purpose: str, code: str, now: dt.datetime) -> None:
    salt = secrets.token_hex(16)
    conn.execute(
        text(
            "INSERT INTO otp_codes (phone_hash, purpose, code_hash, salt, created_at, expires_at) "
            "VALUES (:p, CAST(:pu AS otp_purpose), :c, :s, :now, :exp)"
        ),
        {"p": phone_hash, "pu": purpose, "c": _code_hash(salt, code), "s": salt,
         "now": now, "exp": now + CODE_TTL},
    )


def check_code(conn: Connection, phone_hash: str, purpose: str, code: str, now: dt.datetime) -> bool:
    """True once for the right code. Only the newest code for phone+purpose counts."""
    row = conn.execute(
        text(
            "SELECT id, code_hash, salt, expires_at, used_at, wrong_tries FROM otp_codes "
            "WHERE phone_hash = :p AND purpose = CAST(:pu AS otp_purpose) "
            "ORDER BY created_at DESC, id DESC LIMIT 1 FOR UPDATE"
        ),
        {"p": phone_hash, "pu": purpose},
    ).one_or_none()
    if row is None or row.used_at is not None or now >= row.expires_at:
        return False
    if row.wrong_tries >= MAX_WRONG_TRIES:
        return False
    if not hmac.compare_digest(row.code_hash, _code_hash(row.salt, code)):
        conn.execute(text("UPDATE otp_codes SET wrong_tries = wrong_tries + 1 WHERE id = :i"), {"i": row.id})
        return False
    conn.execute(text("UPDATE otp_codes SET used_at = :now WHERE id = :i"), {"now": now, "i": row.id})
    return True
