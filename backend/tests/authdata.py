"""Helpers that put fake users straight into geopost_test for the auth tests.

All phone numbers are fake (+999..., the dev-only range).
"""

from app.auth.passwords import hash_password

GOOD_PASSWORD = "rose2cottage"
NEW_PASSWORD = "mango7tree"


def phone(n: int) -> str:
    return f"+999{n:08d}"


def make_user(api, n: int, role: str = "resident", password: str | None = GOOD_PASSWORD,
              status: str = "active", partner_status: str | None = None, name: str = "Demo User"):
    """Create a user (and a delivery_partners row for partners). Returns its id."""
    user_id = api.scalar(
        "INSERT INTO users (phone_e164, password_hash, display_name, role, status) "
        "VALUES (:p, :h, :n, CAST(:r AS user_role), CAST(:s AS user_status)) RETURNING id",
        p=phone(n), h=hash_password(password) if password else None, n=name, r=role, s=status,
    )
    if role == "delivery_partner":
        api.sql(
            "INSERT INTO delivery_partners (user_id, hub_name, status) "
            "VALUES (:u, 'Demo Hub', CAST(:s AS partner_status))",
            u=user_id, s=partner_status or "approved",
        )
    return user_id


def request_code(api, n: int, purpose: str):
    return api.post("/auth/otp/request", {"phone": phone(n), "purpose": purpose})


def verify(api, n: int, purpose: str, code: str):
    return api.post("/auth/otp/verify", {"phone": phone(n), "purpose": purpose, "code": code})


def otp_flow(api, n: int, purpose: str):
    """Request + verify with the captured code. Returns the verify response."""
    assert request_code(api, n, purpose).status_code == 202
    return verify(api, n, purpose, api.sender.last_code())
