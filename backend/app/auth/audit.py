"""access_log writes (account events, house events since B3, delivery events since B4). Never phone
numbers, passwords, codes, tokens, tickets or coordinates in details (the
database also rejects phone and coordinate keys).
"""

import datetime as dt
import json

from sqlalchemy import Connection, text


def log(conn: Connection, action: str, now: dt.datetime, actor_user_id=None,
        actor_role: str | None = None, details: dict | None = None, house_id=None,
        parcel_id=None) -> None:
    conn.execute(
        text(
            "INSERT INTO access_log (at, actor_user_id, actor_role, action, house_id, parcel_id, details) "
            "VALUES (:at, :u, CAST(:r AS user_role), :a, :h, :pc, CAST(:d AS jsonb))"
        ),
        {"at": now, "u": actor_user_id, "r": actor_role, "a": action, "h": house_id,
         "pc": parcel_id, "d": json.dumps(details or {})},
    )
