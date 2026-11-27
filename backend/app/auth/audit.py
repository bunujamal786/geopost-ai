"""access_log writes for account events. Never phone numbers, passwords,
codes, tokens or tickets in details (the database also rejects phone keys).
"""

import datetime as dt
import json

from sqlalchemy import Connection, text


def log(conn: Connection, action: str, now: dt.datetime, actor_user_id=None,
        actor_role: str | None = None, details: dict | None = None) -> None:
    conn.execute(
        text(
            "INSERT INTO access_log (at, actor_user_id, actor_role, action, details) "
            "VALUES (:at, :u, CAST(:r AS user_role), :a, CAST(:d AS jsonb))"
        ),
        {"at": now, "u": actor_user_id, "r": actor_role, "a": action, "d": json.dumps(details or {})},
    )
