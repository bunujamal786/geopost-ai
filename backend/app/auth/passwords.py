"""Password hashing (Argon2id, argon2-cffi defaults) and the app's password rules.

Passwords are never logged, returned or put in error text. Only hashes are stored.
"""

import re
from functools import lru_cache

from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError

MIN_LENGTH = 8
MAX_LENGTH = 128  # refused before hashing, so a huge input cannot slow the server

# Same rules as the app (mobile/lib/data/auth_repository.dart PasswordRules).
_LETTER = re.compile(r"[A-Za-z]")
_NUMBER = re.compile(r"[0-9]")

_hasher = PasswordHasher()  # Argon2id with argon2-cffi's default parameters


def check_password_rules(password: str) -> list[str]:
    """Names of the rules this password fails (empty list = good)."""
    failed = []
    if len(password) < MIN_LENGTH:
        failed.append("too_short")
    if len(password) > MAX_LENGTH:
        failed.append("too_long")
    if not _LETTER.search(password):
        failed.append("needs_letter")
    if not _NUMBER.search(password):
        failed.append("needs_number")
    return failed


def hash_password(password: str) -> str:
    if len(password) > MAX_LENGTH:
        raise ValueError("password too long")  # never includes the password
    return _hasher.hash(password)


def verify_password(password_hash: str | None, password: str) -> bool:
    """True if the password matches. Never raises on a wrong password or bad hash."""
    if not password_hash or len(password) > MAX_LENGTH:
        return False
    try:
        return _hasher.verify(password_hash, password)
    except (VerificationError, InvalidHashError):
        return False


def needs_rehash(password_hash: str) -> bool:
    return _hasher.check_needs_rehash(password_hash)


@lru_cache
def _dummy_hash() -> str:
    return _hasher.hash("dummy-password-for-timing-1")


def dummy_verify(password: str) -> bool:
    """Spend the same time as a real check when the user does not exist. Always False."""
    verify_password(_dummy_hash(), password)
    return False
