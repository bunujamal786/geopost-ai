"""Small shared pieces: phone check, hashing, the clock, JSON errors.

Phone numbers are never logged or returned in full: use last4() / masked().
"""

import datetime as dt
import hashlib
import re

from fastapi.responses import JSONResponse

_APP_PHONE = re.compile(r"^\+91[6-9][0-9]{9}$")
_DEV_PHONE = re.compile(r"^\+999[0-9]{8}$")  # the fake seed range, dev only


def valid_phone(phone: object, app_env: str) -> bool:
    if not isinstance(phone, str):
        return False
    return bool(_APP_PHONE.fullmatch(phone) or (app_env == "dev" and _DEV_PHONE.fullmatch(phone)))


def sha256_hex(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def phone_key(phone: str) -> str:
    """Rate-limit / lookup key for a phone. Never the phone itself."""
    return sha256_hex("phone:" + phone)


def ip_key(ip: str) -> str:
    return sha256_hex("ip:" + ip)


def last4(phone: str | None) -> str | None:
    return phone[-4:] if phone else None


def masked(phone: str) -> str:
    return "****" + phone[-4:]


def utc_now() -> dt.datetime:
    return dt.datetime.now(dt.UTC)


def get_now() -> dt.datetime:
    """FastAPI dependency for the current time. Tests replace it with a fake clock."""
    return utc_now()


class AuthError(Exception):
    """Raised by auth dependencies; turned into {"error": code} by the app."""

    def __init__(self, status: int, code: str) -> None:
        super().__init__(code)
        self.status, self.code = status, code


class Utf8JSONResponse(JSONResponse):
    """JSON that says its charset, so browsers show "·" correctly (not "Â·")."""

    media_type = "application/json; charset=utf-8"


def error(status: int, code: str, **extra) -> JSONResponse:
    """A short error code, never a sentence and never a user value."""
    return Utf8JSONResponse(status_code=status, content={"error": code, **extra})
