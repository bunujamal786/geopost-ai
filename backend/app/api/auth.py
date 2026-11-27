"""/api/v1/auth: one-time codes (item 4). Accounts and sessions come in item 5.

Answers never reveal whether a number has an account. Errors are short codes.
Phone numbers, codes, tokens and tickets are never logged.
"""

import datetime as dt
from typing import Annotated

from fastapi import APIRouter, Depends, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel
from sqlalchemy import Connection

from app.auth import limits, otp, sessions, users
from app.auth.common import error, get_now, ip_key, phone_key, valid_phone
from app.config import Settings, get_settings
from app.db import get_db

router = APIRouter(prefix="/auth", tags=["auth"])

Db = Annotated[Connection, Depends(get_db)]
Now = Annotated[dt.datetime, Depends(get_now)]


def get_settings_dep() -> Settings:
    return get_settings()


SettingsDep = Annotated[Settings, Depends(get_settings_dep)]


def get_otp_sender(settings: SettingsDep) -> otp.OtpSender | None:
    return otp.sender_for(settings)


class OtpRequest(BaseModel):
    phone: str
    purpose: str


class OtpVerify(BaseModel):
    phone: str
    purpose: str
    code: str


SENT = {"sent": True, "retry_after": int(limits.OTP_GAP.total_seconds())}


def _should_send(conn: Connection, phone: str, purpose: str) -> bool:
    if purpose == "signup":
        return True  # the account check happens after verify
    user = users.by_phone(conn, phone)
    if purpose in ("login", "reset"):
        return users.can_sign_in(user)
    return users.can_set_up_partner(user)  # setup


@router.post("/otp/request", status_code=202)
def otp_request(
    body: OtpRequest,
    request: Request,
    conn: Db,
    now: Now,
    settings: SettingsDep,
    sender: Annotated[otp.OtpSender | None, Depends(get_otp_sender)],
):
    if body.purpose not in otp.PURPOSES:
        return error(422, "invalid_purpose")
    if not valid_phone(body.phone, settings.app_env):
        return error(422, "invalid_mobile")
    if sender is None:
        return error(503, "sms_not_set_up")  # nothing stored

    p_key = phone_key(body.phone)
    i_key = ip_key(request.client.host if request.client else "unknown")
    limits.cleanup(conn, now)
    wait = limits.otp_send_retry_after(conn, p_key, i_key, now)
    if wait is not None:
        return error(429, "too_many_tries", retry_after=wait)
    # Count every accepted request, sent or not, so limits never reveal accounts.
    limits.record(conn, "otp_send", p_key, now)
    limits.record(conn, "otp_send", i_key, now)

    if _should_send(conn, body.phone, body.purpose):
        code = otp.new_code()
        otp.store_code(conn, p_key, body.purpose, code, now)
        sender.send(body.phone, body.purpose, code)
    return JSONResponse(status_code=202, content=SENT)


@router.post("/otp/verify")
def otp_verify(body: OtpVerify, conn: Db, now: Now, settings: SettingsDep):
    if body.purpose not in otp.PURPOSES:
        return error(422, "invalid_purpose")
    if not valid_phone(body.phone, settings.app_env):
        return error(422, "invalid_mobile")
    code_ok = (
        len(body.code) == 6
        and body.code.isascii()
        and body.code.isdigit()
        and otp.check_code(conn, phone_key(body.phone), body.purpose, body.code, now)
    )
    if not code_ok:
        return error(400, "wrong_or_expired_code")  # wrong_tries is still saved

    user = users.by_phone(conn, body.phone)
    if body.purpose == "login":
        if not users.can_sign_in(user):
            return error(400, "wrong_or_expired_code")
        return sessions.create_session(conn, user.id, user.role, now)
    if body.purpose == "signup":
        return {"ticket": sessions.create_ticket(conn, None, body.phone, "signup", now)}
    if body.purpose == "reset":
        if not users.can_sign_in(user):
            return error(400, "wrong_or_expired_code")
        return {"ticket": sessions.create_ticket(conn, user.id, body.phone, "reset", now)}
    # setup
    if not users.can_set_up_partner(user):
        return error(400, "wrong_or_expired_code")
    return {"ticket": sessions.create_ticket(conn, user.id, body.phone, "setup", now)}
