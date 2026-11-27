import pytest

from app.auth import passwords
from app.auth.passwords import (
    check_password_rules,
    dummy_verify,
    hash_password,
    needs_rehash,
    verify_password,
)

GOOD = "rose2cottage"


def test_hash_is_not_the_password_and_differs_each_time():
    a, b = hash_password(GOOD), hash_password(GOOD)
    assert GOOD not in a
    assert a != b
    assert a.startswith("$argon2id$")


def test_verify_true_and_false():
    h = hash_password(GOOD)
    assert verify_password(h, GOOD) is True
    assert verify_password(h, "rose2cottagE") is False
    assert verify_password(h, "") is False


def test_verify_never_raises_on_bad_input():
    assert verify_password(None, GOOD) is False
    assert verify_password("", GOOD) is False
    assert verify_password("not-a-hash", GOOD) is False


def test_fresh_hash_needs_no_rehash():
    assert needs_rehash(hash_password(GOOD)) is False


@pytest.mark.parametrize(
    ("password", "failed"),
    [
        ("rose2cottage", []),
        ("abcd1234", []),
        ("abc123", ["too_short"]),
        ("abcdefgh", ["needs_number"]),
        ("12345678", ["needs_letter"]),
        ("", ["too_short", "needs_letter", "needs_number"]),
        ("éééééé12", ["needs_letter"]),  # same as the app: A-Z / a-z only
        ("a1" * 64, []),  # exactly 128
        ("a1" * 64 + "x", ["too_long"]),
    ],
)
def test_password_rules(password, failed):
    assert check_password_rules(password) == failed


def test_long_password_refused_before_hashing(monkeypatch):
    calls = []

    class SpyHasher:
        def hash(self, p):
            calls.append("hash")
            return "x"

        def verify(self, h, p):
            calls.append("verify")
            return True

    monkeypatch.setattr(passwords, "_hasher", SpyHasher())
    with pytest.raises(ValueError) as exc:
        hash_password("a1" * 65)
    assert "a1a1" not in str(exc.value)
    assert verify_password("$argon2id$whatever", "a1" * 65) is False
    assert calls == []


def test_dummy_verify_always_false():
    assert dummy_verify(GOOD) is False
    assert dummy_verify("dummy-password-for-timing-1") is False
