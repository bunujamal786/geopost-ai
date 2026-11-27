"""Item 4: one-time codes and rate limits (fake clock, no sleeping)."""

import logging
import re

import pytest

from app import config
from app.api import auth as auth_api
from tests.authdata import make_user, otp_flow, phone, request_code, verify

SENT = {"sent": True, "retry_after": 60}


def _wrong(code: str) -> str:
    return f"{(int(code) + 1) % 1_000_000:06d}"


# --- request ---------------------------------------------------------------

@pytest.mark.parametrize("bad", ["", "9876543210", "+9198765", "+915123456789", "+91987654321x",
                                 "+9199999999999", "+99912"])
def test_invalid_number(api, bad):
    r = api.post("/auth/otp/request", {"phone": bad, "purpose": "signup"})
    assert r.status_code == 422
    assert r.json() == {"error": "invalid_mobile"}


def test_app_number_format_accepted(api):
    r = api.post("/auth/otp/request", {"phone": "+916000000001", "purpose": "signup"})
    assert (r.status_code, r.json()) == (202, SENT)


def test_bad_body_is_not_echoed(api):
    r = api.post("/auth/otp/request", {"phone": 99900000001, "purpose": "signup"})
    assert r.status_code == 422
    assert r.json() == {"error": "invalid_request"}
    assert "99900000001" not in r.text


def test_unknown_purpose(api):
    r = request_code(api, 1, "anything")
    assert (r.status_code, r.json()) == (422, {"error": "invalid_purpose"})


def test_signup_always_sends(api):
    assert (request_code(api, 1, "signup").json()) == SENT
    assert len(api.sender.sent) == 1


@pytest.mark.parametrize("purpose", ["login", "reset"])
def test_login_and_reset_send_only_for_active_users(api, purpose):
    make_user(api, 1)
    make_user(api, 2, status="blocked")
    make_user(api, 3, role="delivery_partner", partner_status="blocked")
    for n in (1, 2, 3, 4):  # 4 has no account
        r = request_code(api, n, purpose)
        assert (r.status_code, r.json()) == (202, SENT)  # same answer every time
    assert [p for p, _, _ in api.sender.sent] == [phone(1)]


def test_setup_sends_only_for_approved_partner_without_password(api):
    make_user(api, 1, role="delivery_partner", password=None)                       # yes
    make_user(api, 2, role="delivery_partner")                                     # has password
    make_user(api, 3, role="delivery_partner", password=None, partner_status="blocked")
    make_user(api, 4, password=None)                                               # resident
    make_user(api, 5, role="admin", password=None)
    for n in (1, 2, 3, 4, 5, 6):
        r = request_code(api, n, "setup")
        assert (r.status_code, r.json()) == (202, SENT)
    assert [p for p, _, _ in api.sender.sent] == [phone(1)]


# --- verify ------------------------------------------------------------------

def test_login_code_gives_a_session_once(api):
    make_user(api, 1)
    request_code(api, 1, "login")
    code = api.sender.last_code()
    r = verify(api, 1, "login", code)
    assert r.status_code == 200
    body = r.json()
    assert set(body) == {"token", "role", "expires_at"} and body["role"] == "resident"
    assert body["expires_at"].startswith("2026-12-27")  # resident: 30 days
    again = verify(api, 1, "login", code)
    assert (again.status_code, again.json()) == (400, {"error": "wrong_or_expired_code"})


@pytest.mark.parametrize("purpose", ["signup", "reset", "setup"])
def test_ticket_purposes(api, purpose):
    if purpose == "reset":
        make_user(api, 1)
    if purpose == "setup":
        make_user(api, 1, role="delivery_partner", password=None)
    r = otp_flow(api, 1, purpose)
    assert r.status_code == 200
    ticket = r.json()["ticket"]
    assert set(r.json()) == {"ticket"}
    # only the hash is stored
    assert api.scalar("SELECT count(*) FROM auth_tickets WHERE ticket_hash = :t", t=ticket) == 0
    assert api.scalar("SELECT count(*) FROM auth_tickets") == 1


def test_old_code_dies_when_a_new_one_is_sent(api):
    make_user(api, 1)
    request_code(api, 1, "login")
    first = api.sender.last_code()
    api.clock.advance(seconds=60)
    request_code(api, 1, "login")
    second = api.sender.last_code()
    if first != second:  # 1 in a million they are equal
        assert verify(api, 1, "login", first).status_code == 400
    assert verify(api, 1, "login", second).status_code == 200


def test_code_expires_after_5_minutes(api):
    make_user(api, 1)
    request_code(api, 1, "login")
    api.clock.advance(minutes=5)
    assert verify(api, 1, "login", api.sender.last_code()).status_code == 400


def test_code_still_works_just_before_5_minutes(api):
    make_user(api, 1)
    request_code(api, 1, "login")
    api.clock.advance(minutes=4, seconds=59)
    assert verify(api, 1, "login", api.sender.last_code()).status_code == 200


def test_fifth_wrong_try_kills_the_code(api):
    make_user(api, 1)
    request_code(api, 1, "login")
    code = api.sender.last_code()
    for _ in range(5):
        assert verify(api, 1, "login", _wrong(code)).status_code == 400
    assert verify(api, 1, "login", code).status_code == 400


def test_four_wrong_tries_then_right_works(api):
    make_user(api, 1)
    request_code(api, 1, "login")
    code = api.sender.last_code()
    for _ in range(4):
        verify(api, 1, "login", _wrong(code))
    assert verify(api, 1, "login", code).status_code == 200


@pytest.mark.parametrize("bad", ["12345", "1234567", "abcdef", "١٢٣٤٥٦"])
def test_malformed_code(api, bad):
    make_user(api, 1)
    request_code(api, 1, "login")
    assert verify(api, 1, "login", bad).json() == {"error": "wrong_or_expired_code"}


def test_code_for_one_purpose_does_not_work_for_another(api):
    make_user(api, 1)
    request_code(api, 1, "reset")
    assert verify(api, 1, "login", api.sender.last_code()).status_code == 400


def test_login_code_refused_if_user_blocked_meanwhile(api):
    uid = make_user(api, 1)
    request_code(api, 1, "login")
    api.sql("UPDATE users SET status = 'blocked' WHERE id = :u", u=uid)
    assert verify(api, 1, "login", api.sender.last_code()).status_code == 400


# --- rate limits -----------------------------------------------------------------

def _too_many(r, retry_after):
    assert r.status_code == 429
    assert r.json() == {"error": "too_many_tries", "retry_after": retry_after}


def test_60_seconds_between_sends(api):
    assert request_code(api, 1, "signup").status_code == 202
    _too_many(request_code(api, 1, "signup"), 60)
    api.clock.advance(seconds=59)
    _too_many(request_code(api, 1, "signup"), 1)
    api.clock.advance(seconds=1)
    assert request_code(api, 1, "signup").status_code == 202


def test_max_3_per_15_minutes(api):
    for _ in range(3):
        assert request_code(api, 1, "signup").status_code == 202
        api.clock.advance(seconds=60)
    _too_many(request_code(api, 1, "signup"), 15 * 60 - 180)  # first send + 15 min
    api.clock.advance(seconds=15 * 60 - 180)
    assert request_code(api, 1, "signup").status_code == 202


def test_max_10_per_day(api):
    for _ in range(10):
        assert request_code(api, 1, "signup").status_code == 202
        api.clock.advance(minutes=6)
    _too_many(request_code(api, 1, "signup"), 24 * 3600 - 60 * 60)
    api.clock.advance(hours=23)
    assert request_code(api, 1, "signup").status_code == 202


def test_limit_applies_to_numbers_without_an_account_too(api):
    assert request_code(api, 1, "login").status_code == 202  # no account: nothing sent
    _too_many(request_code(api, 1, "login"), 60)


def test_max_20_per_hour_per_ip(api):
    for n in range(20):
        assert request_code(api, 100 + n, "signup").status_code == 202
        api.clock.advance(seconds=30)
    _too_many(request_code(api, 200, "signup"), 3600 - 600)
    api.clock.advance(seconds=3600 - 600)
    assert request_code(api, 200, "signup").status_code == 202


def test_limits_store_no_phone(api):
    request_code(api, 1, "signup")
    keys = [r[0] for r in api.sql("SELECT key_hash FROM auth_attempts")]
    assert keys and all(re.fullmatch(r"[0-9a-f]{64}", k) for k in keys)
    assert all("99900000001" not in k for k in keys)


def test_old_attempt_rows_are_cleaned_up(api):
    request_code(api, 1, "signup")
    api.clock.advance(days=3)
    request_code(api, 2, "signup")
    assert api.scalar("SELECT count(*) FROM auth_attempts") == 2  # only the new phone + IP rows


# --- dev sender, logs and non-dev --------------------------------------------------

def test_dev_sender_logs_one_line_with_last4_only(api, caplog):
    api.client.app.dependency_overrides.pop(auth_api.get_otp_sender)
    make_user(api, 4521)
    caplog.set_level(logging.DEBUG)
    request_code(api, 4521, "login")
    lines = [r.getMessage() for r in caplog.records if "DEV OTP" in r.getMessage()]
    assert len(lines) == 1
    m = re.fullmatch(r"DEV OTP for \*\*\*\*4521 \(login\): (\d{6})", lines[0])
    assert m
    code = m.group(1)
    token = verify(api, 4521, "login", code).json()["token"]
    others = "\n".join(r.getMessage() for r in caplog.records if r.getMessage() != lines[0])
    for secret in (phone(4521), "99900004521", code, token):
        assert secret not in others
    assert phone(4521) not in lines[0]


def test_no_sender_outside_dev(api, monkeypatch):
    api.client.app.dependency_overrides.pop(auth_api.get_otp_sender)
    monkeypatch.setenv("APP_ENV", "production")
    config.get_settings.cache_clear()
    r = api.post("/auth/otp/request", {"phone": "+916000000001", "purpose": "signup"})
    assert (r.status_code, r.json()) == (503, {"error": "sms_not_set_up"})
    assert api.scalar("SELECT count(*) FROM otp_codes") == 0
    assert api.scalar("SELECT count(*) FROM auth_attempts") == 0


def test_fake_numbers_refused_outside_dev(api, monkeypatch):
    monkeypatch.setenv("APP_ENV", "production")
    config.get_settings.cache_clear()
    assert request_code(api, 1, "signup").json() == {"error": "invalid_mobile"}
