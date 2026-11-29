"""access_log writes (account events, and house events since B3). Never phone
numbers, passwords, codes, tokens, tickets or coordinates in details (the
database also rejects phone and coordinate keys).
"""

import datetime as dt
import json

from sqlalchemy import Connection, text


def log(conn: Connection, action: str, now: dt.datetime, actor_user_id=None,
        actor_role: str | None = None, details: dict | None = None, house_id=None) -> None:
    conn.execute(
        text(
            "INSERT INTO access_log (at, actor_user_id, actor_role, action, house_id, details) "
            "VALUES (:at, :u, CAST(:r AS user_role), :a, :h, CAST(:d AS jsonb))"
        ),
        {"at": now, "u": actor_user_id, "r": actor_role, "a": action, "h": house_id,
         "d": json.dumps(details or {})},
    )
