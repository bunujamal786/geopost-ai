"""Dev seed: FAKE demo data only. Run from backend/:  python -m app.seed

- Refuses unless APP_ENV=dev and the database is on this computer.
- Safe to run twice: rows are matched on fixed keys and never duplicated.
- One fake resident per house (Rashid Ali owns Rose Cottage), so B3 can test
  that a resident cannot see another resident's house. A database seeded by
  the older version (all houses owned by Rashid Ali) is corrected in place.
- No real people, phone numbers or house locations:
  * names, house names and House IDs are the app's demo data;
  * phone numbers use +999, an ITU-reserved code no country or person has;
  * entrance points are fictional points in the sea near 0°, 0°, NOT the
    app's demo points (those are inside the real pilot village);
  * household members keep phone_last4 only. A member row linked to a seed
    user holds the last 4 digits of that user's +999 number (B3); rows without
    an account keep fake digits that match NO seed user;
  * every seeded house has an owner member row (relationship owner, access
    full, linked to the owner).
- Parcels (B4): "today" is the date in Asia/Kolkata. Partner One has five
  parcels today (one already delivered, one house without delivery consent,
  two houses with calls not allowed), Partner Two has one, and one parcel from
  yesterday is still open (the hub would reassign it). Open parcels have
  access_ends_at NULL; rows from the older seed (open, but with an end set to
  the next day at 10:42 UTC) are corrected. Seed houses sit about 280 m to
  2.8 km apart; a house still at its older seed point is moved there (a pin
  moved by hand is left alone).
- access_log gets no rows: it is append-only, so seeded rows could never be
  removed (real entries come with B4).
- Prints only counts, never phone numbers or points.
"""

import datetime as dt
import sys

from sqlalchemy import Connection, text
from sqlalchemy.engine import make_url

from app.config import get_settings
from app.db import get_engine
from app.delivery.days import delivery_today

LOCAL_HOSTS = {"127.0.0.1", "localhost", "::1"}

ADMIN = {"phone": "+99900000001", "name": "Anita Menon", "role": "admin"}
PARTNERS = [
    {"phone": "+99900000011", "name": "Demo Partner One", "hub": "Mongam Demo Hub"},
    {"phone": "+99900000012", "name": "Demo Partner Two", "hub": "Mongam Demo Hub"},
]
# (code, name, road, area, pin, landmarks, note, verification, consent, calls,
#  owner name, owner phone (+999, fake), (lat, lon) entrance point in the sea
#  near 0°, 0°). The owner's member row gets the last 4 digits of the owner's phone.
HOUSES = [
    ("GP-7K4-92M-Q31", "Rose Cottage", "Kozhithai Road", "Mongam, Manjeri", "676121",
     ["India Post, Olamathil", "Blue gate", "Opposite the mosque"],
     "Blue gate with a white wall. Ring the bell by the mango tree.",
     "verified", True, True, "Rashid Ali", "+99900000021", (-0.0020, 0.0030)),
    ("GP-3QD-71N-K28", "Palliyal House", "Olamathil Road", "Olamathil", "676121",
     ["Opposite the mosque"], "Green gate opposite the mosque. Second house in the lane.",
     "verified", True, True, "Fathima Palliyal", "+99900000022", (-0.0040, 0.0045)),
    ("GP-8MR-24T-W53", "Kunnath Villa", "Kozhithai Road", "Kozhithai Road", "676121",
     ["Second lane after the school"], "Second lane after the school.",
     "pending", False, False, "Suresh Kunnath", "+99900000023", (-0.0090, 0.0060)),
    ("GP-5HX-62C-P17", "Thekkan Home", "School Road", "Mongam", "676121",
     ["Blue gate, Mongam"], None,
     "verified", True, False, "Mary Thekkan", "+99900000024", (-0.0030, 0.0120)),
    ("GP-6TB-35K-H82", "Puthiya Veedu", "Pokkalathur Road", "Olamathil", "676121",
     ["Near the bus stop"], "White gate next to the bus stop. House behind the tea shop.",
     "verified", True, False, "Abdul Salam", "+99900000025", (-0.0150, 0.0100)),
    ("GP-2WN-58R-D46", "Kizhakkethil", "Pokkalathur Road", "Pokkalathur", "676121",
     ["Big mango tree"], None,
     "verified", True, False, "Lakshmi K", "+99900000026", (-0.0180, 0.0220)),
]

ROSE_COTTAGE = "GP-7K4-92M-Q31"

# Parcels: (house code, partner index, day offset from today, recipient, status).
# Recipients are the owners (fake names); a parcel is matched on house + date +
# recipient, so a rerun never adds it twice and never resets one a partner closed.
PARCELS = [
    ("GP-7K4-92M-Q31", 0, 0, "Rashid Ali", "assigned"),        # consent, calls
    ("GP-3QD-71N-K28", 0, 0, "Fathima Palliyal", "assigned"),  # consent, calls
    ("GP-8MR-24T-W53", 0, 0, "Suresh Kunnath", "assigned"),    # NO consent, no calls
    ("GP-6TB-35K-H82", 0, 0, "Abdul Salam", "assigned"),       # consent, calls NOT allowed
    ("GP-5HX-62C-P17", 0, 0, "Mary Thekkan", "delivered"),     # already delivered today
    ("GP-2WN-58R-D46", 1, 0, "Lakshmi K", "assigned"),         # the OTHER partner's parcel
    ("GP-3QD-71N-K28", 0, -1, "Fathima Palliyal", "assigned"), # yesterday, still open
]

# Other Rose Cottage household members (app demo), no accounts. Last 4 digits only;
# these digits match no seed user's number (checked by tests).
ROSE_OTHER_MEMBERS = [
    ("Sameera Rashid", "spouse", "id_and_entrance", "0873"),
    ("Ayisha Rashid", "child", "id_only", "3340"),
    ("Moideen Haji", "parent", "id_only", "7712"),
]

TABLES = ("users", "houses", "household_members", "delivery_partners", "parcels", "access_log")


class SeedRefused(RuntimeError):
    pass


def check_allowed() -> None:
    """Raise SeedRefused unless APP_ENV=dev and the database is local."""
    settings = get_settings()
    if settings.app_env != "dev":
        raise SeedRefused(f"Seed refused: APP_ENV is {settings.app_env!r}, it must be 'dev'.")
    host = make_url(settings.database_url.get_secret_value()).host
    if host not in LOCAL_HOSTS:
        raise SeedRefused("Seed refused: DATABASE_URL is not a database on this computer.")


def _user(conn: Connection, phone: str, name: str, role: str) -> str:
    conn.execute(
        text(
            "INSERT INTO users (phone_e164, display_name, role) VALUES (:p, :n, :r) "
            "ON CONFLICT (phone_e164) DO NOTHING"
        ),
        {"p": phone, "n": name, "r": role},
    )
    return conn.execute(text("SELECT id FROM users WHERE phone_e164 = :p"), {"p": phone}).scalar_one()


def _point(lat: float, lon: float) -> str:
    # Fictional, in the open sea south of 0°, 0° (Gulf of Guinea). Never a house.
    return f"SRID=4326;POINT({lon:.4f} {lat:.4f})"


def _old_point(i: int) -> str:
    """Where the older seed (B1-B3) put house i: used only to move it."""
    return f"SRID=4326;POINT({0.001 * (i + 1):.4f} {-0.001 * (i + 1):.4f})"


def counts(conn: Connection) -> dict[str, int]:
    return {t: conn.execute(text(f"SELECT count(*) FROM {t}")).scalar_one() for t in TABLES}


def run(conn: Connection, today: dt.date | None = None) -> dict[str, int]:
    """Insert the demo data on an open connection. Returns rows added per table."""
    today = today or delivery_today()
    before = counts(conn)
    now = dt.datetime.now(dt.UTC)

    admin_id = _user(conn, ADMIN["phone"], ADMIN["name"], "admin")

    partner_ids = []
    for p in PARTNERS:
        uid = _user(conn, p["phone"], p["name"], "delivery_partner")
        conn.execute(
            text(
                "INSERT INTO delivery_partners (user_id, hub_name, status, approved_by, approved_at) "
                "VALUES (:u, :hub, 'approved', :a, :at) ON CONFLICT (user_id) DO NOTHING"
            ),
            {"u": uid, "hub": p["hub"], "a": admin_id, "at": now},
        )
        partner_ids.append(
            conn.execute(text("SELECT id FROM delivery_partners WHERE user_id = :u"), {"u": uid}).scalar_one()
        )

    for i, (code, name, road, area, pin, landmarks, note, verification, consent, calls,
            owner_name, owner_phone, (lat, lon)) in enumerate(HOUSES):
        owner_id = _user(conn, owner_phone, owner_name, "resident")
        conn.execute(
            text(
                "INSERT INTO houses (house_code, owner_user_id, house_name, road, area, pin_code, "
                "entrance_point, entrance_note, landmarks, verification_status, "
                "delivery_consent, delivery_consent_changed_at, calls_allowed, calls_allowed_changed_at) "
                "VALUES (:code, :owner, :name, :road, :area, :pin, ST_GeogFromText(:pt), :note, :lm, "
                "CAST(:ver AS verification_status), :consent, :consent_at, :calls, :calls_at) "
                # Correct the owner of a house seeded by the older version.
                "ON CONFLICT (house_code) DO UPDATE SET owner_user_id = EXCLUDED.owner_user_id "
                "WHERE houses.owner_user_id IS DISTINCT FROM EXCLUDED.owner_user_id"
            ),
            {
                "code": code, "owner": owner_id, "name": name, "road": road, "area": area,
                "pin": pin, "pt": _point(lat, lon), "note": note, "lm": landmarks, "ver": verification,
                "consent": consent, "consent_at": now if consent else None,
                "calls": calls, "calls_at": now if calls else None,
            },
        )
        house_id = conn.execute(
            text("SELECT id FROM houses WHERE house_code = :c"), {"c": code}
        ).scalar_one()
        # Spread the houses out (B4): move a house still at its older seed point.
        conn.execute(
            text(
                "UPDATE houses SET entrance_point = ST_GeogFromText(:pt) WHERE id = :h "
                "AND ST_Equals(entrance_point::geometry, ST_GeomFromEWKT(:old))"
            ),
            {"h": house_id, "pt": _point(lat, lon), "old": _old_point(i)},
        )

        # The owner row: added if the house has none, then linked to the owner
        # with the owner's last 4 digits (also corrects older seeds).
        conn.execute(
            text(
                "INSERT INTO household_members (house_id, user_id, name, relationship, access_level) "
                "SELECT :h, :u, :n, 'owner', 'full' WHERE NOT EXISTS "
                "(SELECT 1 FROM household_members WHERE house_id = :h AND relationship = 'owner')"
            ),
            {"h": house_id, "u": owner_id, "n": owner_name},
        )
        conn.execute(
            text(
                "UPDATE household_members SET user_id = :u WHERE house_id = :h "
                "AND relationship = 'owner' AND user_id IS DISTINCT FROM :u"
            ),
            {"h": house_id, "u": owner_id},
        )
        if code == ROSE_COTTAGE:
            for m_name, rel, access, m_last4 in ROSE_OTHER_MEMBERS:
                conn.execute(
                    text(
                        "INSERT INTO household_members (house_id, name, relationship, "
                        "access_level, phone_last4) "
                        "SELECT :h, :n, CAST(:rel AS member_relationship), "
                        "CAST(:acc AS member_access), :l4 "
                        "WHERE NOT EXISTS (SELECT 1 FROM household_members WHERE house_id = :h AND name = :n)"
                    ),
                    {"h": house_id, "n": m_name, "rel": rel, "acc": access, "l4": m_last4},
                )
        # Every linked row holds the last 4 digits of its user's number.
        conn.execute(
            text(
                "UPDATE household_members m SET phone_last4 = right(u.phone_e164, 4) "
                "FROM users u WHERE m.house_id = :h AND m.user_id = u.id "
                "AND u.phone_e164 IS NOT NULL "
                "AND m.phone_last4 IS DISTINCT FROM right(u.phone_e164, 4)"
            ),
            {"h": house_id},
        )

    _parcels(conn, today, partner_ids, now)

    after = counts(conn)
    return {t: after[t] - before[t] for t in TABLES}


def _parcels(conn: Connection, today: dt.date, partner_ids: list[str], now: dt.datetime) -> None:
    codes = [h[0] for h in HOUSES]
    # Older seeds gave open parcels an end time (next day 10:42 UTC). In B4 an
    # open parcel has no end time: clear exactly those rows.
    conn.execute(
        text(
            "UPDATE parcels SET access_ends_at = NULL WHERE status = 'assigned' "
            "AND access_ends_at = ((delivery_date + 1) + time '10:42') AT TIME ZONE 'UTC' "
            "AND house_id IN (SELECT id FROM houses WHERE house_code = ANY(:codes))"
        ),
        {"codes": codes},
    )
    for code, partner, offset, recipient, status in PARCELS:
        delivered = status == "delivered"
        conn.execute(
            text(
                "INSERT INTO parcels (house_id, assigned_partner_id, delivery_date, recipient_name, "
                "status, handed_to, completed_at, access_ends_at) "
                "SELECT h.id, :p, :d, :n, CAST(:s AS parcel_status), "
                "CAST(:handed AS parcel_handed_to), :done, :done "
                "FROM houses h WHERE h.house_code = :code AND NOT EXISTS (SELECT 1 FROM parcels "
                "WHERE house_id = h.id AND delivery_date = :d AND recipient_name = :n)"
            ),
            {
                "code": code, "p": partner_ids[partner], "d": today + dt.timedelta(days=offset),
                "n": recipient, "s": status, "handed": "resident" if delivered else None,
                "done": now if delivered else None,
            },
        )


def main() -> int:
    try:
        check_allowed()
    except SeedRefused as exc:
        print(exc, file=sys.stderr)
        return 1
    with get_engine().begin() as conn:
        added = run(conn)
        total = counts(conn)
    print("Seed done (fake demo data). Rows added this run / total:")
    for t in TABLES:
        print(f"  {t:<18} +{added[t]:<3} total {total[t]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
