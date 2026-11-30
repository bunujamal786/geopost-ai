"""Item 6: app.manage (approved partner list, admins) and the reviewer number."""

import pytest
from fastapi.testclient import TestClient

from app import config, manage
from tests.authdata import (
    GOOD_PASSWORD,
    NEW_PASSWORD,
    make_user,
    otp_flow,
    phone,
    request_code,
    verify,
)

REVIEW_N = 7777
REVIEW_OTP = "424242"


def run(api, *argv):
    with api.engine.begin() as conn:
        return manage.run(conn, list(argv), api.clock.now)


def refused(api, *argv):
    with pytest.raises(manage.ManageError) as exc:
        run(api, *argv)
    return str(exc.value)


def last_action(api):
    return api.sql("SELECT action, actor_user_id, details FROM access_log ORDER BY id DESC LIMIT 1").one()


# --- app.manage ------------------------------------------------------------------------

def test_add_partner_creates_an_approved_partner(api):
    out = run(api, "add-partner", "--phone", phone(4521), "--name", "Demo Partner", "--hub", "Demo Hub")
    assert "****4521" in out and phone(4521) not in out and "99900004521" not in out
    row = api.sql(
        "SELECT u.role::text, u.password_hash, dp.status::text, dp.hub_name FROM users u "
        "JOIN delivery_partners dp ON dp.user_id = u.id WHERE u.phone_e164 = :p", p=phone(4521)
    ).one()
    assert tuple(row) == ("delivery_partner", None, "approved", "Demo Hub")
    action, actor, details = last_action(api)
    assert (action, actor) == ("partner_added", None)
    assert phone(4521) not in str(details)


def test_add_partner_twice_does_not_duplicate(api):
    run(api, "add-partner", "--phone", phone(1), "--name", "Demo Partner", "--hub", "Demo Hub")
    assert "already" in run(api, "add-partner", "--phone", phone(1), "--name", "Demo Partner", "--hub", "Demo Hub")
    assert api.scalar("SELECT count(*) FROM delivery_partners") == 1


def test_add_partner_reuses_a_partner_user_without_a_row(api):
    api.sql("INSERT INTO users (phone_e164, display_name, role) VALUES (:p, 'Demo', 'delivery_partner')", p=phone(1))
    assert "existing user" in run(api, "add-partner", "--phone", phone(1), "--name", "Demo", "--hub", "Demo Hub")
    assert api.scalar("SELECT count(*) FROM users") == 1


@pytest.mark.parametrize("role", ["resident", "admin"])
def test_add_partner_refuses_other_roles(api, role):
    make_user(api, 1, role=role)
    msg = refused(api, "add-partner", "--phone", phone(1), "--name", "Demo", "--hub", "Demo Hub")
    assert "no role change" in msg and phone(1) not in msg
    assert api.scalar("SELECT role::text FROM users WHERE phone_e164 = :p", p=phone(1)) == role
    assert api.scalar("SELECT count(*) FROM delivery_partners") == 0


def test_add_partner_refuses_a_blocked_partner(api):
    make_user(api, 1, role="delivery_partner", partner_status="blocked")
    assert "unblock-partner" in refused(api, "add-partner", "--phone", phone(1), "--name", "D", "--hub", "H")


def test_block_ends_sessions_and_unblock_restores(api):
    make_user(api, 1, role="delivery_partner")
    token = api.post("/auth/login", {"phone": phone(1), "password": GOOD_PASSWORD}).json()["token"]
    run(api, "block-partner", "--phone", phone(1))
    assert last_action(api)[0] == "partner_blocked"
    assert api.get("/me", token=token).status_code == 401
    assert api.scalar("SELECT count(*) FROM sessions WHERE revoked_at IS NULL") == 0
    assert api.post("/auth/login", {"phone": phone(1), "password": GOOD_PASSWORD}).status_code == 401
    run(api, "unblock-partner", "--phone", phone(1))
    assert last_action(api)[0] == "partner_unblocked"
    assert api.post("/auth/login", {"phone": phone(1), "password": GOOD_PASSWORD}).status_code == 200


def test_block_refuses_non_partners(api):
    make_user(api, 1)
    assert "not a delivery partner" in refused(api, "block-partner", "--phone", phone(1))


def test_new_partner_sets_password_with_first_time_setup(api):
    run(api, "add-partner", "--phone", phone(1), "--name", "Demo Partner", "--hub", "Demo Hub")
    ticket = otp_flow(api, 1, "setup").json()["ticket"]
    r = api.post("/auth/partner/setup", {"ticket": ticket, "password": NEW_PASSWORD})
    assert r.status_code == 200 and r.json()["role"] == "delivery_partner"


def test_add_admin_and_admin_sets_password_with_reset(api):
    run(api, "add-admin", "--phone", phone(9), "--name", "Demo Admin")
    assert last_action(api)[0] == "admin_added"
    ticket = otp_flow(api, 9, "reset").json()["ticket"]
    r = api.post("/auth/password/reset", {"ticket": ticket, "new_password": NEW_PASSWORD})
    assert r.status_code == 200 and r.json()["role"] == "admin"
    assert "already" in run(api, "add-admin", "--phone", phone(9), "--name", "Demo Admin")


def test_add_admin_refuses_existing_resident(api):
    make_user(api, 1)
    assert "no role change" in refused(api, "add-admin", "--phone", phone(1), "--name", "Demo")


@pytest.mark.parametrize("bad", ["12345", "+9112345", "+91 98765 43210"])
def test_manage_refuses_invalid_numbers(api, bad):
    assert "valid mobile" in refused(api, "add-partner", "--phone", bad, "--name", "D", "--hub", "H")


def test_manage_refuses_outside_dev(api, monkeypatch, capsys):
    monkeypatch.setenv("APP_ENV", "production")
    config.get_settings.cache_clear()
    monkeypatch.setattr(manage, "transaction", lambda: pytest.fail("touched the database"))
    assert manage.main(["add-admin", "--phone", phone(1), "--name", "Demo"]) == 1
    assert "Refused" in capsys.readouterr().err


def test_manage_refuses_a_remote_database(api, use_database_url, capsys):
    use_database_url("postgresql+psycopg://u:p@db.example.com:5432/geopost")
    assert manage.main(["add-admin", "--phone", phone(1), "--name", "Demo"]) == 1


# --- reviewer number ---------------------------------------------------------------------

@pytest.fixture
def review_on(api, monkeypatch):
    monkeypatch.setenv("REVIEW_LOGIN_ENABLED", "true")
    monkeypatch.setenv("REVIEW_PHONE", phone(REVIEW_N))
    monkeypatch.setenv("REVIEW_OTP", REVIEW_OTP)
    config.get_settings.cache_clear()
    return api


def test_review_off_by_default(api, monkeypatch):
    monkeypatch.setenv("REVIEW_PHONE", phone(REVIEW_N))
    monkeypatch.setenv("REVIEW_OTP", REVIEW_OTP)
    config.get_settings.cache_clear()
    assert config.get_settings().review_login_enabled is False
    make_user(api, REVIEW_N)
    request_code(api, REVIEW_N, "login")
    assert len(api.sender.sent) == 1  # a normal code was sent
    if api.sender.last_code() != REVIEW_OTP:
        assert verify(api, REVIEW_N, "login", REVIEW_OTP).status_code == 400


def test_review_login_works_and_is_logged(review_on):
    api = review_on
    r = request_code(api, REVIEW_N, "login")
    assert (r.status_code, r.json()) == (202, {"sent": True, "retry_after": 60})
    assert api.sender.sent == []  # nothing sent
    v = verify(api, REVIEW_N, "login", REVIEW_OTP)
    assert v.status_code == 200 and v.json()["role"] == "resident"
    uid = api.scalar("SELECT id FROM users WHERE phone_e164 = :p", p=phone(REVIEW_N))
    assert api.scalar(
        "SELECT action FROM access_log WHERE actor_user_id = :u ORDER BY id DESC LIMIT 1", u=uid
    ) == "review_signed_in"
    # single use per request
    assert verify(api, REVIEW_N, "login", REVIEW_OTP).status_code == 400
    api.clock.advance(seconds=60)
    request_code(api, REVIEW_N, "login")
    assert verify(api, REVIEW_N, "login", REVIEW_OTP).status_code == 200


def test_review_code_is_rate_limited(review_on):
    api = review_on
    request_code(api, REVIEW_N, "login")
    assert request_code(api, REVIEW_N, "login").status_code == 429


def test_review_code_only_for_that_number(review_on):
    api = review_on
    make_user(api, 1)
    request_code(api, 1, "login")
    if api.sender.last_code() != REVIEW_OTP:
        assert verify(api, 1, "login", REVIEW_OTP).status_code == 400


@pytest.mark.parametrize("purpose", ["reset", "setup", "signup"])
def test_review_code_never_for_other_purposes(review_on, purpose):
    api = review_on
    make_user(api, REVIEW_N)
    request_code(api, REVIEW_N, purpose)
    sent = [c for _, p, c in api.sender.sent if p == purpose]
    if not sent or sent[-1] != REVIEW_OTP:
        assert verify(api, REVIEW_N, purpose, REVIEW_OTP).status_code == 400


def test_review_password_login_is_logged_as_review(review_on):
    api = review_on
    uid = make_user(api, REVIEW_N)
    assert api.post("/auth/login", {"phone": phone(REVIEW_N), "password": GOOD_PASSWORD}).status_code == 200
    assert api.scalar(
        "SELECT action FROM access_log WHERE actor_user_id = :u ORDER BY id DESC LIMIT 1", u=uid
    ) == "review_signed_in"


def test_review_number_cannot_become_admin(review_on):
    assert "review number" in refused(review_on, "add-admin", "--phone", phone(REVIEW_N), "--name", "X")


# --- start-up checks -----------------------------------------------------------------------

@pytest.mark.parametrize(
    ("env", "needle"),
    [
        ({"REVIEW_PHONE": "", "REVIEW_OTP": REVIEW_OTP}, "REVIEW_PHONE and REVIEW_OTP"),
        ({"REVIEW_PHONE": phone(REVIEW_N), "REVIEW_OTP": ""}, "REVIEW_PHONE and REVIEW_OTP"),
        ({"REVIEW_PHONE": phone(REVIEW_N), "REVIEW_OTP": "12345"}, "6 digits"),
        ({"REVIEW_PHONE": phone(REVIEW_N), "REVIEW_OTP": "12345a"}, "6 digits"),
        ({"REVIEW_PHONE": "12345", "REVIEW_OTP": REVIEW_OTP}, "+91 mobile"),
    ],
)
def test_startup_fails_clearly_on_bad_review_settings(api, monkeypatch, env, needle):
    monkeypatch.setenv("REVIEW_LOGIN_ENABLED", "true")
    for k, v in env.items():
        monkeypatch.setenv(k, v)
    config.get_settings.cache_clear()
    from app.main import create_app

    with pytest.raises(config.SettingsError) as exc:
        create_app()
    assert needle in str(exc.value)
    for value in env.values():
        if value:
            assert value not in str(exc.value)


@pytest.mark.parametrize("role", ["delivery_partner", "admin"])
def test_startup_fails_if_review_number_is_partner_or_admin(review_on, role):
    from app.main import StartupError, create_app

    make_user(review_on, REVIEW_N, role=role)
    with pytest.raises(StartupError) as exc, TestClient(create_app()):
        pass
    assert "resident" in str(exc.value) and phone(REVIEW_N) not in str(exc.value)


def test_startup_ok_when_review_number_is_a_resident(review_on):
    from app.main import create_app

    make_user(review_on, REVIEW_N)
    with TestClient(create_app()) as c:
        assert c.get("/api/v1/health").status_code == 200


def test_env_example_has_review_switched_off():
    text = (config.BACKEND_DIR / ".env.example").read_text()
    assert "REVIEW_LOGIN_ENABLED=false" in text
    assert "REVIEW_PHONE=\n" in text and "REVIEW_OTP=\n" in text
