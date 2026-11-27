"""/api/v1/auth: one-time codes, accounts, sessions.

Answers never reveal whether a number has an account. Errors are short codes.
Phone numbers, codes, tokens and tickets are never logged.
"""

import datetime as dt
from typing import Annotated

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel
from sqlalchemy import Connection, text

from app.auth import audit, limits, otp, passwords, sessions, users
from app.auth.common import (
    Utf8JSONResponse,
    error,
    get_now,
    ip_key,
    phone_key,
    valid_phone,
)
from app.auth.deps import SignedIn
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


class Signup(BaseModel):
    ticket: str
    name: str
    password: str


class Login(BaseModel):
    phone: str
    password: str


class Reset(BaseModel):
    ticket: str
    new_password: str


class PartnerSetup(BaseModel):
    ticket: str
    password: str


class ChangePassword(BaseModel):
    current_password: str
    new_password: str


SENT = {"sent": True, "retry_after": int(limits.OTP_GAP.total_seconds())}


def is_review(settings: Settings, phone: str) -> bool:
    """The store reviewers' test number (only when switched on in backend/.env)."""
    return settings.review_login_enabled and phone == settings.review_phone


def _signed_in_action(settings: Settings, phone: str | None) -> str:
    return "review_signed_in" if phone and is_review(settings, phone) else "signed_in"


def _review_user(conn: Connection, phone: str):
    """The review account: always a resident, created on first use."""
    user = users.by_phone(conn, phone)
    if user is None:
        conn.execute(
            text("INSERT INTO users (phone_e164, display_name, role) VALUES (:p, 'App Reviewer', 'resident')"),
            {"p": phone},
        )
        user = users.by_phone(conn, phone)
    return user if user.role == "resident" and users.can_sign_in(user) else None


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
    sessions.cleanup_tickets(conn, now)
    wait = limits.otp_send_retry_after(conn, p_key, i_key, now)
    if wait is not None:
        return error(429, "too_many_tries", retry_after=wait)
    # Count every accepted request, sent or not, so limits never reveal accounts.
    limits.record(conn, "otp_send", p_key, now)
    limits.record(conn, "otp_send", i_key, now)

    if body.purpose == "login" and is_review(settings, body.phone):
        # Nothing is sent: the fixed REVIEW_OTP works once for this request.
        otp.store_code(conn, p_key, "login", settings.review_otp.get_secret_value(), now)
    elif _should_send(conn, body.phone, body.purpose):
        code = otp.new_code()
        otp.store_code(conn, p_key, body.purpose, code, now)
        sender.send(body.phone, body.purpose, code)
    return Utf8JSONResponse(status_code=202, content=SENT)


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
        if is_review(settings, body.phone):
            user = _review_user(conn, body.phone)
        if not users.can_sign_in(user):
            return error(400, "wrong_or_expired_code")
        action = _signed_in_action(settings, body.phone)
        audit.log(conn, action, now, user.id, user.role, {"method": "otp"})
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


# --- accounts (item 5) -----------------------------------------------------------

def _weak(password: str):
    failed = passwords.check_password_rules(password)
    return error(422, "weak_password", rules=failed) if failed else None


def _set_password(conn: Connection, user_id, password: str) -> None:
    conn.execute(
        text("UPDATE users SET password_hash = :h, updated_at = now() WHERE id = :u"),
        {"h": passwords.hash_password(password), "u": user_id},
    )


def _end_sessions(conn: Connection, user_id, now: dt.datetime, keep_session=None) -> None:
    conn.execute(
        text(
            "UPDATE sessions SET revoked_at = :now WHERE user_id = :u AND revoked_at IS NULL "
            "AND (CAST(:keep AS uuid) IS NULL OR id <> CAST(:keep AS uuid))"
        ),
        {"now": now, "u": user_id, "keep": keep_session},
    )


INVALID_TICKET = (400, "invalid_or_expired_ticket")
LOGIN_FAILED = (401, "wrong_mobile_or_password")


@router.post("/signup")
def signup(body: Signup, conn: Db, now: Now):
    name = body.name.strip()
    if not 1 <= len(name) <= 60:
        return error(422, "invalid_name")
    if weak := _weak(body.password):
        return weak  # checked before the ticket is used, so it is not wasted
    used = sessions.use_ticket(conn, body.ticket, "signup", now)
    if used is None:
        return error(*INVALID_TICKET)
    _, phone = used
    if users.by_phone(conn, phone) is not None:
        return error(409, "account_exists")
    user_id = conn.execute(
        text(
            "INSERT INTO users (phone_e164, password_hash, display_name, role) "
            "VALUES (:p, :h, :n, 'resident') RETURNING id"  # never any other role
        ),
        {"p": phone, "h": passwords.hash_password(body.password), "n": name},
    ).scalar_one()
    audit.log(conn, "signed_up", now, user_id, "resident")
    return sessions.create_session(conn, user_id, "resident", now)


@router.post("/login")
def login(body: Login, conn: Db, now: Now, settings: SettingsDep):
    if not valid_phone(body.phone, settings.app_env):
        return error(*LOGIN_FAILED)
    p_key = phone_key(body.phone)
    wait = limits.login_locked_retry_after(conn, p_key, now)
    if wait is not None:
        return error(429, "too_many_tries", retry_after=wait)  # even a right password
    user = users.by_phone(conn, body.phone)
    if users.can_sign_in(user) and user.password_hash:
        ok = passwords.verify_password(user.password_hash, body.password)
    else:
        ok = passwords.dummy_verify(body.password)  # same time as a real check
    if not ok:
        limits.record(conn, "login_fail", p_key, now)  # not in access_log
        return error(*LOGIN_FAILED)
    if passwords.needs_rehash(user.password_hash):
        _set_password(conn, user.id, body.password)
    action = _signed_in_action(settings, body.phone)
    audit.log(conn, action, now, user.id, user.role, {"method": "password"})
    return sessions.create_session(conn, user.id, user.role, now)


@router.post("/password/reset")
def password_reset(body: Reset, conn: Db, now: Now):
    if weak := _weak(body.new_password):
        return weak
    used = sessions.use_ticket(conn, body.ticket, "reset", now)
    if used is None:
        return error(*INVALID_TICKET)
    user = users.by_id(conn, used[0])
    if not users.can_sign_in(user):
        return error(*INVALID_TICKET)
    _set_password(conn, user.id, body.new_password)
    _end_sessions(conn, user.id, now)  # ALL sessions
    audit.log(conn, "password_reset", now, user.id, user.role)
    return sessions.create_session(conn, user.id, user.role, now)


@router.post("/partner/setup")
def partner_setup(body: PartnerSetup, conn: Db, now: Now):
    if weak := _weak(body.password):
        return weak
    used = sessions.use_ticket(conn, body.ticket, "setup", now)
    if used is None:
        return error(*INVALID_TICKET)
    user = users.by_id(conn, used[0])
    if not users.can_set_up_partner(user):
        return error(*INVALID_TICKET)
    _set_password(conn, user.id, body.password)
    audit.log(conn, "partner_password_set", now, user.id, user.role)
    return sessions.create_session(conn, user.id, user.role, now)


@router.post("/password/change")
def password_change(body: ChangePassword, user: SignedIn, conn: Db, now: Now):
    if not passwords.verify_password(user.password_hash, body.current_password):
        return error(400, "wrong_current_password")
    if weak := _weak(body.new_password):
        return weak
    _set_password(conn, user.id, body.new_password)
    _end_sessions(conn, user.id, now, keep_session=user.session_id)  # all OTHER sessions
    audit.log(conn, "password_changed", now, user.id, user.role)
    return {"changed": True}


@router.post("/logout", status_code=204)
def logout(user: SignedIn, conn: Db, now: Now):
    conn.execute(text("UPDATE sessions SET revoked_at = :now WHERE id = :i"), {"now": now, "i": user.session_id})
    audit.log(conn, "signed_out", now, user.id, user.role)
    return Response(status_code=204)
