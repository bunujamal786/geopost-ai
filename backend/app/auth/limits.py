"""Rate limits, stored in PostgreSQL (auth_attempts), keyed by sha256 of the
phone or IP, never the value itself. Every function takes `now`, so tests move
a fake clock instead of sleeping.
"""

import datetime as dt
import math

from sqlalchemy import Connection, text

MIN = dt.timedelta(minutes=1)

# OTP send
OTP_GAP = dt.timedelta(seconds=60)
OTP_WINDOW, OTP_WINDOW_MAX = 15 * MIN, 3
OTP_DAY, OTP_DAY_MAX = dt.timedelta(days=1), 10
IP_WINDOW, IP_WINDOW_MAX = 60 * MIN, 20

# Password log-in
LOGIN_FAIL_WINDOW, LOGIN_FAIL_MAX = 15 * MIN, 5
LOGIN_LOCK = 15 * MIN

KEEP = dt.timedelta(days=2)


def _times(conn: Connection, kind: str, key_hash: str, since: dt.datetime) -> list[dt.datetime]:
    return list(
        conn.execute(
            text(
                "SELECT at FROM auth_attempts WHERE kind = CAST(:k AS auth_attempt_kind) "
                "AND key_hash = :h AND at > :since ORDER BY at"
            ),
            {"k": kind, "h": key_hash, "since": since},
        ).scalars()
    )


def _seconds(delta: dt.timedelta) -> int:
    return max(1, math.ceil(delta.total_seconds()))


def record(conn: Connection, kind: str, key_hash: str, now: dt.datetime) -> None:
    conn.execute(
        text("INSERT INTO auth_attempts (kind, key_hash, at) VALUES (CAST(:k AS auth_attempt_kind), :h, :at)"),
        {"k": kind, "h": key_hash, "at": now},
    )


def cleanup(conn: Connection, now: dt.datetime) -> None:
    """Rows older than 2 days are not needed by any limit."""
    conn.execute(text("DELETE FROM auth_attempts WHERE at < :t"), {"t": now - KEEP})


def otp_send_retry_after(conn: Connection, phone_hash: str, ip_hash: str, now: dt.datetime) -> int | None:
    """Seconds to wait before another OTP may be sent, or None if allowed now."""
    waits: list[dt.timedelta] = []
    day = _times(conn, "otp_send", phone_hash, now - OTP_DAY)
    if day:
        if now - day[-1] < OTP_GAP:
            waits.append(day[-1] + OTP_GAP - now)
        window = [t for t in day if t > now - OTP_WINDOW]
        if len(window) >= OTP_WINDOW_MAX:
            waits.append(window[-OTP_WINDOW_MAX] + OTP_WINDOW - now)
        if len(day) >= OTP_DAY_MAX:
            waits.append(day[-OTP_DAY_MAX] + OTP_DAY - now)
    ip = _times(conn, "otp_send", ip_hash, now - IP_WINDOW)
    if len(ip) >= IP_WINDOW_MAX:
        waits.append(ip[-IP_WINDOW_MAX] + IP_WINDOW - now)
    return _seconds(max(waits)) if waits else None


def login_locked_retry_after(conn: Connection, phone_hash: str, now: dt.datetime) -> int | None:
    """Seconds left on a log-in lock-out, or None if not locked.

    Locked for 15 minutes from the failure that made it 5 failures within 15 minutes.
    """
    fails = _times(conn, "login_fail", phone_hash, now - LOGIN_FAIL_WINDOW - LOGIN_LOCK)
    locked_until = None
    for i in range(LOGIN_FAIL_MAX - 1, len(fails)):
        if fails[i] - fails[i - LOGIN_FAIL_MAX + 1] <= LOGIN_FAIL_WINDOW:
            locked_until = fails[i] + LOGIN_LOCK
    if locked_until and now < locked_until:
        return _seconds(locked_until - now)
    return None
