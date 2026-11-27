"""User lookups for login. Phone numbers are used only inside SQL parameters."""

from sqlalchemy import Connection, text

_USER_SQL = (
    "SELECT u.id, u.role::text AS role, u.status::text AS status, u.password_hash, "
    "u.display_name, u.phone_e164, dp.status::text AS partner_status "
    "FROM users u LEFT JOIN delivery_partners dp ON dp.user_id = u.id "
)


def by_phone(conn: Connection, phone: str):
    return conn.execute(text(_USER_SQL + "WHERE u.phone_e164 = :p"), {"p": phone}).one_or_none()


def by_id(conn: Connection, user_id):
    return conn.execute(text(_USER_SQL + "WHERE u.id = :i"), {"i": user_id}).one_or_none()


def can_sign_in(user) -> bool:
    """Active, and a delivery partner only while their row is approved."""
    if user is None or user.status != "active":
        return False
    return user.role != "delivery_partner" or user.partner_status == "approved"


def can_set_up_partner(user) -> bool:
    """An approved partner who has no password yet (first-time set-up)."""
    return (
        user is not None
        and user.status == "active"
        and user.role == "delivery_partner"
        and user.partner_status == "approved"
        and user.password_hash is None
    )
