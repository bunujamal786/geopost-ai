"""House IDs: GP-XXX-XXX-XXX from an alphabet without 0/O/1/I, made with
`secrets`, retried on a clash. The House ID never changes after registration.
"""

import secrets

from sqlalchemy import Connection, text

ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
MAX_TRIES = 20


def random_code() -> str:
    groups = ("".join(secrets.choice(ALPHABET) for _ in range(3)) for _ in range(3))
    return "GP-" + "-".join(groups)


generator = random_code  # tests swap this to force a clash


class NoFreeCode(RuntimeError):
    pass


def new_house_code(conn: Connection) -> str:
    for _ in range(MAX_TRIES):
        code = generator()
        if conn.execute(text("SELECT 1 FROM houses WHERE house_code = :c"), {"c": code}).first() is None:
            return code
    raise NoFreeCode("no free House ID after several tries")
