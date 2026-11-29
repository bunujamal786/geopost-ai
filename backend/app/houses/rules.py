"""Input rules for house data (the same rules as the app).

A Check collects the NAMES of bad fields; the answer is
422 {"error": "invalid_request", "fields": [...]}. Values are never echoed,
logged or put in error text (they can hold coordinates, names or numbers).
"""

import datetime as dt
import math
import re

from app.auth.common import error

PIN_RE = re.compile(r"^[1-9][0-9]{5}$")
MAX_LANDMARKS, MAX_LANDMARK_LEN = 6, 40
MAX_FUTURE = dt.timedelta(minutes=5)
SOURCES = ("resident_confirmed", "gps_reading")
UNKNOWN = "unknown_field"
_CONTROL = re.compile(r"[\x00-\x1f\x7f]")
_CONTROL_EXCEPT_NEWLINE = re.compile(r"[\x00-\x09\x0b-\x1f\x7f]")

ABSENT = object()  # the key was not sent (PATCH: keep the stored value)


class Invalid(Exception):
    def __init__(self, fields: list[str]) -> None:
        super().__init__("invalid_request")
        self.fields = sorted(set(fields))

    def response(self):
        return error(422, "invalid_request", fields=self.fields)


def _number(value) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    value = float(value)
    return value if math.isfinite(value) else None


class Check:
    def __init__(self, body: dict, allowed: set[str]) -> None:
        self.body, self.bad = body, []
        if set(body) - allowed:
            self.bad.append(UNKNOWN)

    def has(self, key: str) -> bool:
        return key in self.body

    def fail(self, key: str) -> None:
        self.bad.append(key)

    def done(self) -> None:
        if self.bad:
            raise Invalid(self.bad)

    # --- single values ---------------------------------------------------------

    def text(self, key: str, lo: int, hi: int, *, required: bool = True, multiline: bool = False):
        """Trimmed text of lo..hi characters. Optional fields: None/"" -> None."""
        value = self.body.get(key, ABSENT)
        if value is ABSENT or value is None:
            if required:
                self.fail(key)
            return ABSENT if value is ABSENT else None
        if not isinstance(value, str):
            self.fail(key)
            return None
        value = value.strip()
        bad_chars = (_CONTROL_EXCEPT_NEWLINE if multiline else _CONTROL).search(value)
        if bad_chars or len(value) > hi or (len(value) < lo and (required or value)):
            self.fail(key)
            return None
        return value or None

    def pin(self, key: str = "pin_code", *, required: bool = True):
        value = self.body.get(key, ABSENT)
        if value is ABSENT and not required:
            return ABSENT
        if not isinstance(value, str) or not PIN_RE.fullmatch(value.strip()):
            self.fail(key)
            return None
        return value.strip()

    def boolean(self, key: str, *, required: bool = True):
        value = self.body.get(key, ABSENT)
        if value is ABSENT and not required:
            return ABSENT
        if not isinstance(value, bool):
            self.fail(key)
            return None
        return value

    def choice(self, key: str, options, *, default=ABSENT):
        value = self.body.get(key, ABSENT)
        if value is ABSENT:
            return default
        if value not in options:
            self.fail(key)
            return None
        return value

    def point(self, key: str, *, required: bool = True):
        """{lat, lon} -> (lat, lon)."""
        value = self.body.get(key, ABSENT)
        if value is ABSENT and not required:
            return ABSENT
        parsed = _point(value)
        if parsed is None:
            self.fail(key)
        return parsed

    def reading(self, key: str, now: dt.datetime):
        """A GPS reading {lat, lon, accuracy_m, captured_at}: all four or refused.

        Returns ABSENT (not sent), None (sent as null: no reading) or a dict.
        """
        value = self.body.get(key, ABSENT)
        if value is ABSENT or value is None:
            return value
        if not isinstance(value, dict) or set(value) != {"lat", "lon", "accuracy_m", "captured_at"}:
            self.fail(key)
            return None
        point = _point({"lat": value["lat"], "lon": value["lon"]})
        accuracy = _number(value["accuracy_m"])
        at = _time(value["captured_at"])
        if point is None or accuracy is None or not 0 <= accuracy <= 1000 or at is None or at > now + MAX_FUTURE:
            self.fail(key)
            return None
        return {"lat": point[0], "lon": point[1], "accuracy_m": accuracy, "captured_at": at}

    def landmarks(self, key: str = "landmarks", *, required: bool = False):
        value = self.body.get(key, ABSENT)
        if value is ABSENT and not required:
            return ABSENT
        cleaned = clean_landmarks(value)
        if cleaned is None:
            self.fail(key)
        return cleaned


def _point(value) -> tuple[float, float] | None:
    if not isinstance(value, dict) or set(value) != {"lat", "lon"}:
        return None
    lat, lon = _number(value["lat"]), _number(value["lon"])
    if lat is None or lon is None or not -90 <= lat <= 90 or not -180 <= lon <= 180:
        return None
    return lat, lon


def _time(value) -> dt.datetime | None:
    """An ISO 8601 time WITH a time zone (a phone clock without one is ambiguous)."""
    if not isinstance(value, str) or len(value) > 40:
        return None
    try:
        parsed = dt.datetime.fromisoformat(value)  # accepts "Z" too
    except ValueError:
        return None
    return parsed if parsed.tzinfo is not None else None


def clean_landmarks(value) -> list[str] | None:
    """The app's LandmarkRules: max 6, each 1-40 characters after trim, no
    duplicates ignoring case. None if the list breaks a rule."""
    if not isinstance(value, list) or len(value) > MAX_LANDMARKS:
        return None
    out, seen = [], set()
    for item in value:
        if not isinstance(item, str):
            return None
        item = item.strip()
        if not item or len(item) > MAX_LANDMARK_LEN or _CONTROL.search(item) or item.lower() in seen:
            return None
        seen.add(item.lower())
        out.append(item)
    return out


def point_wkt(lat: float, lon: float) -> str:
    return f"SRID=4326;POINT({lon:.8f} {lat:.8f})"
