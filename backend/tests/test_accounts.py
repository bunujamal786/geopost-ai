"""Item 5: accounts, sessions, roles (fake clock, fake +999 numbers)."""

import json
import re
from typing import Annotated

import pytest
from argon2 import PasswordHasher
from fastapi import APIRouter, Depends

from app.api import auth as auth_api
from app.auth.deps import require_role
from tests.authdata import GOOD_PASSWORD, NEW_PASSWORD, make_user, otp_flow, phone

FAILED = {"error": "wrong_mobile_or_password"}
NOT_SIGNED_IN = {"error": "not_signed_in"}


def login(api, n, password=GOOD_PASSWORD):
    return api.post("/auth/login", {"phone": phone(n), "password": password})


def token_for(api, n, password=GOOD_PASSWORD) -> str:
    r = login(api, n, password)
    assert r.status_code == 200, r.json()
    return r.json()["token"]


def ticket(api, n, purpose) -> str:
    r = otp_flow(api, n, purpose)
    assert r.status_code == 200, r.json()
    return r.json()["ticket"]


def signup(api, n, name="Demo Resident", password=GOOD_PASSWORD, t=None, **extra):
    t = t or ticket(api, n, "signup")
    return api.post("/auth/signup", {"ticket": t, "name": name, "password": password, **extra})


def actions(api, user_id=None) -> list[str]:
    if user_id is None:
        return [r[0] for r in api.sql("SELECT action FROM access_log ORDER BY id")]
    return [r[0] for r in api.sql(
        "SELECT action FROM access_log WHERE actor_user_id = :u ORDER BY id", u=user_id)]


def user_id_of(api, n):
    return api.scalar("SELECT id FROM users WHERE phone_e164 = :p", p=phone(n))


# --- signup ------------------------------------------------------------------------

def test_signup_creates_a_resident_and_signs_in(api):
    r = signup(api, 1, name="  Demo Resident  ")
    assert r.status_code == 200
    body = r.json()
    assert body["role"] == "resident" and body["token"]
    me = api.get("/me", token=body["token"]).json()
    assert me["display_name"] == "Demo Resident" and me["phone_last4"] == "0001"
    assert actions(api, user_id_of(api, 1)) == ["signed_up"]


def test_signup_can_never_create_partner_or_admin(api):
    r = signup(api, 1, role="admin")
    assert r.status_code == 200 and r.json()["role"] == "resident"
    assert api.scalar("SELECT role::text FROM users WHERE phone_e164 = :p", p=phone(1)) == "resident"


def test_signup_weak_password_keeps_the_ticket(api):
    t = ticket(api, 1, "signup")
    r = signup(api, 1, password="short1", t=t)
    assert (r.status_code, r.json()) == (422, {"error": "weak_password", "rules": ["too_short"]})
    assert signup(api, 1, t=t).status_code == 200


@pytest.mark.parametrize("name", ["", "   ", "x" * 61])
def test_signup_name_rules(api, name):
    assert signup(api, 1, name=name).json() == {"error": "invalid_name"}


def test_signup_ticket_works_once(api):
    t = ticket(api, 1, "signup")
    assert signup(api, 1, t=t).status_code == 200
    assert signup(api, 1, t=t).json() == {"error": "invalid_or_expired_ticket"}


def test_signup_ticket_expires_after_10_minutes(api):
    t = ticket(api, 1, "signup")
    api.clock.advance(minutes=10)
    assert signup(api, 1, t=t).json() == {"error": "invalid_or_expired_ticket"}


@pytest.mark.parametrize("bad", ["", "garbage", "abc.+99900000001", "x" * 300])
def test_signup_bad_ticket(api, bad):
    assert signup(api, 1, t=bad or "x").status_code == 400


def test_ticket_holds_no_phone_number(api):
    for purpose, n in (("signup", 4521), ("reset", 4522), ("setup", 4523)):
        if purpose == "reset":
            make_user(api, n)
        if purpose == "setup":
            make_user(api, n, role="delivery_partner", password=None)
        t = ticket(api, n, purpose)
        assert re.fullmatch(r"[A-Za-z0-9_-]{43}", t)  # secrets.token_urlsafe(32)
        digits = phone(n)[1:]
        assert digits not in t and digits[3:] not in t and phone(n) not in t


def test_ticket_is_for_the_number_that_got_the_code(api):
    t = ticket(api, 1, "signup")
    token = signup(api, 1, t=t).json()["token"]
    assert api.get("/me", token=token).json()["phone_last4"] == "0001"


def test_ticket_works_once_and_its_row_is_deleted(api):
    t = ticket(api, 1, "signup")
    assert api.scalar("SELECT count(*) FROM auth_tickets") == 1
    assert signup(api, 1, t=t).status_code == 200
    assert api.scalar("SELECT count(*) FROM auth_tickets") == 0  # row gone, phone with it
    assert signup(api, 1, t=t).json() == {"error": "invalid_or_expired_ticket"}


def test_reset_and_setup_ticket_rows_are_deleted_after_use(api):
    make_user(api, 1)
    make_user(api, 2, role="delivery_partner", password=None)
    r = api.post("/auth/password/reset", {"ticket": ticket(api, 1, "reset"), "new_password": NEW_PASSWORD})
    assert r.status_code == 200
    api.clock.advance(seconds=60)
    s = api.post("/auth/partner/setup", {"ticket": ticket(api, 2, "setup"), "password": NEW_PASSWORD})
    assert s.status_code == 200
    assert api.scalar("SELECT count(*) FROM auth_tickets") == 0


def test_expired_tickets_are_cleaned_up(api):
    ticket(api, 1, "signup")
    api.clock.advance(minutes=10)
    assert api.scalar("SELECT count(*) FROM auth_tickets") == 1
    api.post("/auth/otp/request", {"phone": phone(2), "purpose": "signup"})  # same place as auth_attempts
    assert api.scalar("SELECT count(*) FROM auth_tickets") == 0


def test_wrong_purpose_does_not_use_up_the_ticket(api):
    make_user(api, 1)
    t = ticket(api, 1, "reset")
    assert signup(api, 1, t=t).status_code == 400
    r = api.post("/auth/password/reset", {"ticket": t, "new_password": NEW_PASSWORD})
    assert r.status_code == 200


def test_reset_ticket_does_not_work_for_signup(api):
    make_user(api, 1)
    t = ticket(api, 1, "reset")
    assert signup(api, 1, t=t).status_code == 400


def test_signup_existing_number(api):
    make_user(api, 1, role="delivery_partner")
    r = signup(api, 1)
    assert (r.status_code, r.json()) == (409, {"error": "account_exists"})


# --- login ---------------------------------------------------------------------------

@pytest.mark.parametrize(("role", "hours"), [("resident", 30 * 24), ("delivery_partner", 12), ("admin", 12)])
def test_login_roles_and_session_length(api, role, hours):
    make_user(api, 1, role=role)
    r = login(api, 1)
    assert r.status_code == 200 and r.json()["role"] == role
    import datetime as dt
    expires = dt.datetime.fromisoformat(r.json()["expires_at"])
    assert expires - api.clock.now == dt.timedelta(hours=hours)


def test_login_failures_all_look_the_same(api):
    make_user(api, 1)
    make_user(api, 2, status="blocked")
    make_user(api, 3, password=None)
    make_user(api, 4, role="delivery_partner", partner_status="blocked")
    cases = [login(api, 1, "wrong9password"), login(api, 2), login(api, 3), login(api, 4),
             login(api, 5), api.post("/auth/login", {"phone": "12345", "password": GOOD_PASSWORD})]
    assert [(r.status_code, r.json()) for r in cases] == [(401, FAILED)] * 6


def test_failed_logins_are_not_in_access_log(api):
    make_user(api, 1)
    before = api.scalar("SELECT count(*) FROM access_log")  # append-only: earlier tests' rows stay
    login(api, 1, "wrong9password")
    assert api.scalar("SELECT count(*) FROM access_log") == before
    assert api.scalar("SELECT count(*) FROM auth_attempts WHERE kind = 'login_fail'") == 1


def test_unknown_number_still_runs_the_dummy_check(api, monkeypatch):
    calls = []
    real = auth_api.passwords.dummy_verify
    monkeypatch.setattr(auth_api.passwords, "dummy_verify", lambda p: calls.append(1) or real(p))
    make_user(api, 2, password=None)
    login(api, 1)  # no account
    login(api, 2)  # no password
    assert len(calls) == 2


def test_lockout_after_5_failures_in_15_minutes(api):
    make_user(api, 1)
    for _ in range(5):
        assert login(api, 1, "wrong9password").status_code == 401
        api.clock.advance(seconds=30)
    r = login(api, 1)  # right password, still locked
    assert r.status_code == 429 and r.json()["error"] == "too_many_tries"
    assert r.json()["retry_after"] == 15 * 60 - 30
    api.clock.advance(seconds=15 * 60 - 30)
    assert login(api, 1).status_code == 200


def test_failures_spread_over_more_than_15_minutes_do_not_lock(api):
    make_user(api, 1)
    for _ in range(5):
        login(api, 1, "wrong9password")
        api.clock.advance(minutes=4)
    assert login(api, 1).status_code == 200


def test_login_rehashes_old_hashes(api):
    uid = make_user(api, 1)
    weak = PasswordHasher(time_cost=1, memory_cost=8, parallelism=1).hash(GOOD_PASSWORD)
    api.sql("UPDATE users SET password_hash = :h WHERE id = :u", h=weak, u=uid)
    assert login(api, 1).status_code == 200
    new_hash = api.scalar("SELECT password_hash FROM users WHERE id = :u", u=uid)
    assert new_hash != weak and not auth_api.passwords.needs_rehash(new_hash)


def test_signed_in_logged_for_password_and_otp(api):
    uid = make_user(api, 1)
    login(api, 1)
    otp_flow(api, 1, "login")
    details = [json.loads(r[0]) if isinstance(r[0], str) else r[0] for r in api.sql(
        "SELECT details FROM access_log WHERE actor_user_id = :u ORDER BY id", u=uid)]
    assert actions(api, uid) == ["signed_in", "signed_in"]
    assert details == [{"method": "password"}, {"method": "otp"}]


# --- reset, partner set-up, change, logout --------------------------------------------

def test_reset_ends_all_sessions_and_signs_in(api):
    uid = make_user(api, 1)
    old_a, old_b = token_for(api, 1), token_for(api, 1)
    t = ticket(api, 1, "reset")
    r = api.post("/auth/password/reset", {"ticket": t, "new_password": NEW_PASSWORD})
    assert r.status_code == 200
    assert api.get("/me", token=old_a).json() == NOT_SIGNED_IN
    assert api.get("/me", token=old_b).json() == NOT_SIGNED_IN
    assert api.get("/me", token=r.json()["token"]).status_code == 200
    assert login(api, 1).status_code == 401
    assert login(api, 1, NEW_PASSWORD).status_code == 200
    assert "password_reset" in actions(api, uid)


def test_reset_weak_password(api):
    make_user(api, 1)
    t = ticket(api, 1, "reset")
    r = api.post("/auth/password/reset", {"ticket": t, "new_password": "abcdefgh"})
    assert r.json() == {"error": "weak_password", "rules": ["needs_number"]}


def test_partner_setup(api):
    uid = make_user(api, 1, role="delivery_partner", password=None)
    t = ticket(api, 1, "setup")
    r = api.post("/auth/partner/setup", {"ticket": t, "password": NEW_PASSWORD})
    assert r.status_code == 200 and r.json()["role"] == "delivery_partner"
    assert login(api, 1, NEW_PASSWORD).status_code == 200
    assert "partner_password_set" in actions(api, uid)
    # a second set-up is not possible (the partner has a password now)
    assert api.post("/auth/partner/setup", {"ticket": t, "password": NEW_PASSWORD}).status_code == 400


def test_partner_setup_refused_if_blocked_after_the_code(api):
    uid = make_user(api, 1, role="delivery_partner", password=None)
    t = ticket(api, 1, "setup")
    api.sql("UPDATE delivery_partners SET status = 'blocked' WHERE user_id = :u", u=uid)
    r = api.post("/auth/partner/setup", {"ticket": t, "password": NEW_PASSWORD})
    assert r.json() == {"error": "invalid_or_expired_ticket"}


def test_change_password_ends_other_sessions(api):
    uid = make_user(api, 1)
    mine, other = token_for(api, 1), token_for(api, 1)
    r = api.post("/auth/password/change", {"current_password": GOOD_PASSWORD, "new_password": NEW_PASSWORD},
                 token=mine)
    assert r.status_code == 200
    assert api.get("/me", token=mine).status_code == 200
    assert api.get("/me", token=other).json() == NOT_SIGNED_IN
    assert login(api, 1, NEW_PASSWORD).status_code == 200
    assert "password_changed" in actions(api, uid)


def test_change_password_errors(api):
    make_user(api, 1)
    t = token_for(api, 1)
    wrong = api.post("/auth/password/change", {"current_password": "nope1234x", "new_password": NEW_PASSWORD},
                     token=t)
    assert (wrong.status_code, wrong.json()) == (400, {"error": "wrong_current_password"})
    weak = api.post("/auth/password/change", {"current_password": GOOD_PASSWORD, "new_password": "12345678"},
                    token=t)
    assert weak.json() == {"error": "weak_password", "rules": ["needs_letter"]}
    assert api.post("/auth/password/change", {"current_password": GOOD_PASSWORD,
                                              "new_password": NEW_PASSWORD}).json() == NOT_SIGNED_IN


def test_logout(api):
    uid = make_user(api, 1)
    t = token_for(api, 1)
    r = api.post("/auth/logout", token=t)
    assert r.status_code == 204 and r.content == b""
    assert api.get("/me", token=t).json() == NOT_SIGNED_IN
    assert actions(api, uid)[-1] == "signed_out"


# --- /me and tokens ------------------------------------------------------------------

def test_me_shows_last4_only(api):
    uid = make_user(api, 4521, name="Demo Name")
    r = api.get("/me", token=token_for(api, 4521))
    assert r.json() == {"id": str(uid), "role": "resident", "display_name": "Demo Name", "phone_last4": "4521"}
    assert phone(4521) not in r.text and "99900004521" not in r.text


@pytest.mark.parametrize("header", [None, "", "Bearer", "Bearer ", "Basic abc", "Bearer unknown-token"])
def test_bad_or_missing_token(api, header):
    headers = {} if header is None else {"Authorization": header}
    r = api.client.get("/api/v1/me", headers=headers)
    assert (r.status_code, r.json()) == (401, NOT_SIGNED_IN)


def test_blocked_user_token_stops_working(api):
    uid = make_user(api, 1)
    t = token_for(api, 1)
    api.sql("UPDATE users SET status = 'blocked' WHERE id = :u", u=uid)
    assert api.get("/me", token=t).json() == NOT_SIGNED_IN


def test_partner_token_stops_when_partner_row_blocked(api):
    uid = make_user(api, 1, role="delivery_partner")
    t = token_for(api, 1)
    api.sql("UPDATE delivery_partners SET status = 'blocked' WHERE user_id = :u", u=uid)
    assert api.get("/me", token=t).json() == NOT_SIGNED_IN


def test_resident_session_extends_on_use(api):
    make_user(api, 1)
    t = token_for(api, 1)
    api.clock.advance(days=29)
    assert api.get("/me", token=t).status_code == 200
    api.clock.advance(days=29)
    assert api.get("/me", token=t).status_code == 200  # day 58: extended
    api.clock.advance(days=30)
    assert api.get("/me", token=t).json() == NOT_SIGNED_IN  # 30 days unused


def test_partner_session_ends_after_12_hours_even_when_used(api):
    make_user(api, 1, role="delivery_partner")
    t = token_for(api, 1)
    for _ in range(3):
        api.clock.advance(hours=3, minutes=59)
        assert api.get("/me", token=t).status_code == 200
    api.clock.advance(minutes=3)  # 12 h + 0 min
    assert api.get("/me", token=t).json() == NOT_SIGNED_IN


def test_tokens_are_stored_as_hashes_only(api):
    make_user(api, 1)
    t = token_for(api, 1)
    assert api.scalar("SELECT count(*) FROM sessions WHERE token_hash = :t", t=t) == 0
    assert api.scalar("SELECT count(*) FROM sessions") == 1


# --- roles -------------------------------------------------------------------------------

@pytest.fixture
def admin_route(api):
    """A test-only route behind require_role("admin"); not mounted in the real app."""
    router = APIRouter()

    @router.get("/test-only/admin")
    def admin_only(user: Annotated[object, Depends(require_role("admin"))]):
        return {"ok": True}

    api.client.app.include_router(router, prefix="/api/v1")
    return "/test-only/admin"


def test_require_role(api, admin_route):
    make_user(api, 1)
    make_user(api, 2, role="admin")
    make_user(api, 3, role="delivery_partner")
    for n in (1, 3):
        r = api.get(admin_route, token=token_for(api, n))
        assert (r.status_code, r.json()) == (403, {"error": "wrong_role"})
    assert api.get(admin_route, token=token_for(api, 2)).json() == {"ok": True}
    assert api.get(admin_route).json() == NOT_SIGNED_IN


def test_test_route_is_not_in_the_real_app():
    from app.main import app

    assert not [r for r in app.routes if "test-only" in getattr(r, "path", "")]


# --- nothing secret in access_log -------------------------------------------------------

def test_access_log_has_no_secrets(api):
    make_user(api, 1)
    signup(api, 2)
    t = token_for(api, 1)
    api.post("/auth/password/change", {"current_password": GOOD_PASSWORD, "new_password": NEW_PASSWORD}, token=t)
    api.post("/auth/logout", token=t)
    dump = json.dumps([list(map(str, r)) for r in api.sql("SELECT * FROM access_log")])
    for secret in (phone(1), phone(2), "99900000001", GOOD_PASSWORD, NEW_PASSWORD, t):
        assert secret not in dump
