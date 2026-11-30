"""'Today' for deliveries is the date in India (Asia/Kolkata), whatever the
server's own time zone is. Standard library zoneinfo only."""

import datetime as dt
from zoneinfo import ZoneInfo

DELIVERY_TZ = ZoneInfo("Asia/Kolkata")


def delivery_today(now: dt.datetime | None = None) -> dt.date:
    """The delivery date for an aware 'now' (default: the real clock)."""
    now = now or dt.datetime.now(dt.UTC)
    if now.tzinfo is None:
        raise ValueError("now must be timezone-aware")
    return now.astimezone(DELIVERY_TZ).date()
