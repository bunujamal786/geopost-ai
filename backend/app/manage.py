"""Server console commands (stand-in for the hub's approval screen and the pilot
team's verification queue until B5).

Run from backend/:
    python -m app.manage add-partner --phone +91XXXXXXXXXX --name "..." --hub "..."
    python -m app.manage block-partner --phone +91XXXXXXXXXX
    python -m app.manage unblock-partner --phone +91XXXXXXXXXX
    python -m app.manage add-admin --phone +91XXXXXXXXXX --name "..."
    python -m app.manage verify-house --code GP-XXX-XXX-XXX --status verified|needs_retake|pending
    python -m app.manage clean-photos [--dry-run]
    python -m app.manage add-parcel --house GP-XXX-XXX-XXX --partner-phone +91XXXXXXXXXX --recipient "..." [--date YYYY-MM-DD]
    python -m app.manage reassign-parcel --parcel <id> --partner-phone +91XXXXXXXXXX [--date YYYY-MM-DD]
    python -m app.manage list-parcels [--date YYYY-MM-DD]

Parcel dates default to today in Asia/Kolkata (B4; the hub's stand-in until B5).

Same safety checks as the seed: APP_ENV=dev and a database on this computer.
Output shows the last 4 digits only. Every change writes an access_log row
with actor NULL (= the server console). Admins exist only through this command.
New partners and admins have no password: partners use "First time? Set your
password", admins use "Forgot password" (OTP) to set one.
"""

import argparse
import datetime as dt
import re
import sys
import uuid

from sqlalchemy import Connection, text
from sqlalchemy.engine import make_url

from app.auth import audit, users
from app.auth.common import masked, utc_now, valid_phone
from app.config import get_settings
from app.db import transaction
from app.delivery.days import delivery_today
from app.houses import photo_store

LOCAL_HOSTS = {"127.0.0.1", "localhost", "::1"}


class ManageError(RuntimeError):
    """A refused command. Messages show the last 4 digits only."""


def check_allowed() -> None:
    settings = get_settings()
    if settings.app_env != "dev":
        raise ManageError(f"Refused: APP_ENV is {settings.app_env!r}, it must be 'dev'.")
    if make_url(settings.database_url.get_secret_value()).host not in LOCAL_HOSTS:
        raise ManageError("Refused: DATABASE_URL is not a database on this computer.")


def _check_phone(phone: str) -> None:
    if not valid_phone(phone, get_settings().app_env):
        raise ManageError("Refused: not a valid mobile number (+91 and 10 digits).")


def _clean_name(name: str) -> str:
    name = (name or "").strip()
    if not 1 <= len(name) <= 60:
        raise ManageError("Refused: name must be 1-60 characters.")
    return name


def add_partner(conn: Connection, phone: str, name: str, hub: str, now: dt.datetime) -> str:
    _check_phone(phone)
    name, hub = _clean_name(name), (hub or "").strip()
    if not hub:
        raise ManageError("Refused: --hub is required.")
    user = users.by_phone(conn, phone)
    if user is not None and user.role != "delivery_partner":
        raise ManageError(f"Refused: {masked(phone)} already belongs to a {user.role} account (no role change).")
    if user is None:
        user_id = conn.execute(
            text("INSERT INTO users (phone_e164, display_name, role) VALUES (:p, :n, 'delivery_partner') RETURNING id"),
            {"p": phone, "n": name},
        ).scalar_one()
        reused = False
    else:
        user_id, reused = user.id, True
        if user.partner_status == "approved":
            return f"{masked(phone)} is already an approved partner."
        if user.partner_status == "blocked":
            raise ManageError(f"Refused: {masked(phone)} is blocked. Use unblock-partner.")
    conn.execute(
        text(
            "INSERT INTO delivery_partners (user_id, hub_name, status, approved_at) "
            "VALUES (:u, :hub, 'approved', :now)"
        ),
        {"u": user_id, "hub": hub, "now": now},
    )
    audit.log(conn, "partner_added", now, None, None, {"partner_user_id": str(user_id), "hub": hub})
    return f"Partner {masked(phone)} approved ({'existing' if reused else 'new'} user, hub {hub})."


def _partner(conn: Connection, phone: str):
    _check_phone(phone)
    user = users.by_phone(conn, phone)
    if user is None or user.role != "delivery_partner" or user.partner_status is None:
        raise ManageError(f"Refused: {masked(phone)} is not a delivery partner.")
    return user


def block_partner(conn: Connection, phone: str, now: dt.datetime) -> str:
    user = _partner(conn, phone)
    conn.execute(text("UPDATE delivery_partners SET status = 'blocked' WHERE user_id = :u"), {"u": user.id})
    conn.execute(
        text("UPDATE sessions SET revoked_at = :now WHERE user_id = :u AND revoked_at IS NULL"),
        {"now": now, "u": user.id},
    )
    audit.log(conn, "partner_blocked", now, None, None, {"partner_user_id": str(user.id)})
    return f"Partner {masked(phone)} blocked; their sessions are ended."


def unblock_partner(conn: Connection, phone: str, now: dt.datetime) -> str:
    user = _partner(conn, phone)
    conn.execute(
        text("UPDATE delivery_partners SET status = 'approved', approved_at = :now WHERE user_id = :u"),
        {"now": now, "u": user.id},
    )
    audit.log(conn, "partner_unblocked", now, None, None, {"partner_user_id": str(user.id)})
    return f"Partner {masked(phone)} unblocked."


def add_admin(conn: Connection, phone: str, name: str, now: dt.datetime) -> str:
    _check_phone(phone)
    name = _clean_name(name)
    settings = get_settings()
    if settings.review_login_enabled and phone == settings.review_phone:
        raise ManageError("Refused: that number is the store review number.")
    user = users.by_phone(conn, phone)
    if user is not None:
        if user.role == "admin":
            return f"{masked(phone)} is already an admin."
        raise ManageError(f"Refused: {masked(phone)} already belongs to a {user.role} account (no role change).")
    user_id = conn.execute(
        text("INSERT INTO users (phone_e164, display_name, role) VALUES (:p, :n, 'admin') RETURNING id"),
        {"p": phone, "n": name},
    ).scalar_one()
    audit.log(conn, "admin_added", now, None, None, {"admin_user_id": str(user_id)})
    return f"Admin {masked(phone)} added. They set a password with Forgot password (OTP)."


HOUSE_STATUSES = ("verified", "needs_retake", "pending")
HOUSE_CODE_RE = re.compile(r"^GP-[A-Z0-9]{3}-[A-Z0-9]{3}-[A-Z0-9]{3}$")


def verify_house(conn: Connection, code: str, status: str, now: dt.datetime) -> str:
    """The pilot team's verdict on a house (B5's admin website replaces this)."""
    code = (code or "").strip().upper()
    if not HOUSE_CODE_RE.fullmatch(code):
        raise ManageError("Refused: a House ID looks like GP-XXX-XXX-XXX.")
    if status not in HOUSE_STATUSES:
        raise ManageError("Refused: --status must be verified, needs_retake or pending.")
    house_id = conn.execute(
        text("UPDATE houses SET verification_status = CAST(:s AS verification_status) "
             "WHERE house_code = :c RETURNING id"),
        {"s": status, "c": code},
    ).scalar_one_or_none()
    if house_id is None:
        raise ManageError("Refused: no house has that House ID.")
    audit.log(conn, "house_verification_changed", now, None, None, {"status": status}, house_id=house_id)
    return f"House {code} is now {status}."


FRESH = dt.timedelta(minutes=10)  # an upload may be between writing its file and its row


def clean_photos(conn: Connection, now: dt.datetime, dry_run: bool) -> str:
    """Remove photo files without a row (older than 10 minutes, plus old temp
    files), rows whose file is missing, and proof photos past delete_after
    (B4: 30 days after the delivery; row and file). Prints counts only."""
    house_rows = dict(conn.execute(text("SELECT file_name, id FROM house_photos")).all())
    proof_rows = dict(conn.execute(text("SELECT file_name, id FROM parcel_photos")).all())
    expired = dict(conn.execute(
        text("SELECT file_name, id FROM parcel_photos WHERE delete_after <= :now"), {"now": now}
    ).all())
    folder = photo_store.photo_dir()
    on_disk = photo_store.stored_names()
    known = set(house_rows) | set(proof_rows)
    orphans = [folder / n for n in sorted(on_disk - known)
               if (folder / n).stat().st_mtime < (now - FRESH).timestamp()]
    orphans += photo_store.stale_temp_files(now - FRESH)
    missing_house = [house_rows[n] for n in house_rows if n not in on_disk]
    missing_proof = [proof_rows[n] for n in proof_rows if n not in on_disk and n not in expired]
    missing = len(missing_house) + len(missing_proof)
    if not dry_run:
        for path in orphans:
            path.unlink(missing_ok=True)
        if missing_house:
            conn.execute(text("DELETE FROM house_photos WHERE id = ANY(:ids)"), {"ids": missing_house})
        if missing_proof or expired:
            conn.execute(text("DELETE FROM parcel_photos WHERE id = ANY(:ids)"),
                         {"ids": missing_proof + list(expired.values())})
            photo_store.remove_after_commit(conn, list(expired))
        if orphans or missing or expired:
            audit.log(conn, "photos_cleaned", now, None, None,
                      {"files_removed": len(orphans), "rows_removed": missing, "proofs_expired": len(expired)})
    verb = "would remove" if dry_run else "removed"
    return (f"Photo files without a row: {len(orphans)} ({verb}). "
            f"Rows without a file: {missing} ({verb}). "
            f"Expired proof photos: {len(expired)} ({verb}).")


# --- parcels (B4): the hub's stand-in until the admin website (B5) -------------------

def _approved_partner(conn: Connection, phone: str):
    """The approved delivery partner with this number, with their partner row id."""
    user = _partner(conn, phone)  # refuses a non-partner number
    if user.status != "active" or user.partner_status != "approved":
        raise ManageError(f"Refused: {masked(phone)} is blocked, parcels cannot be given to them.")
    partner_id = conn.execute(
        text("SELECT id FROM delivery_partners WHERE user_id = :u"), {"u": user.id}
    ).scalar_one()
    return user, partner_id


def _date(value: str | None, now: dt.datetime) -> dt.date:
    if value is None:
        return delivery_today(now)
    try:
        return dt.date.fromisoformat(value)
    except ValueError:
        raise ManageError("Refused: --date looks like 2026-11-30.") from None


def _house_id(conn: Connection, code: str) -> tuple[str, str]:
    code = (code or "").strip().upper()
    if not HOUSE_CODE_RE.fullmatch(code):
        raise ManageError("Refused: a House ID looks like GP-XXX-XXX-XXX.")
    house_id = conn.execute(text("SELECT id FROM houses WHERE house_code = :c"), {"c": code}).scalar_one_or_none()
    if house_id is None:
        raise ManageError("Refused: no house has that House ID.")
    return house_id, code


def add_parcel(conn: Connection, code: str, partner_phone: str, recipient: str,
               date: str | None, now: dt.datetime) -> str:
    house_id, code = _house_id(conn, code)
    recipient = _clean_name(recipient)
    user, partner_id = _approved_partner(conn, partner_phone)
    day = _date(date, now)
    parcel_id = conn.execute(
        text(
            "INSERT INTO parcels (house_id, assigned_partner_id, delivery_date, recipient_name) "
            "VALUES (:h, :p, :d, :n) RETURNING id"
        ),
        {"h": house_id, "p": partner_id, "d": day, "n": recipient},
    ).scalar_one()
    audit.log(conn, "parcel_assigned", now, None, None,
              {"partner_user_id": str(user.id), "delivery_date": day.isoformat()},
              house_id=house_id, parcel_id=parcel_id)
    return f"Parcel {parcel_id} for {code} assigned to {masked(partner_phone)} on {day.isoformat()}."


def reassign_parcel(conn: Connection, parcel: str, partner_phone: str, date: str | None,
                    now: dt.datetime) -> str:
    """Give an open parcel, or one with a problem, to a partner (again): it is open
    again, with no problem reason and no saved match. An earlier proof photo goes."""
    try:
        parcel_id = str(uuid.UUID(parcel))
    except (ValueError, TypeError):
        raise ManageError("Refused: no parcel has that id.") from None
    row = conn.execute(
        text("SELECT house_id, status::text AS status, access_ends_at FROM parcels WHERE id = :p FOR UPDATE"),
        {"p": parcel_id},
    ).one_or_none()
    if row is None:
        raise ManageError("Refused: no parcel has that id.")
    is_open = row.status == "assigned" and row.access_ends_at is None
    if not (is_open or row.status == "problem"):
        raise ManageError(f"Refused: the parcel is {row.status} and closed; only an open parcel "
                          "or one with a problem can be reassigned.")
    user, partner_id = _approved_partner(conn, partner_phone)
    day = _date(date, now)
    conn.execute(
        text(
            "UPDATE parcels SET assigned_partner_id = :pt, delivery_date = :d, status = 'assigned', "
            "access_ends_at = NULL, problem_reason = NULL, label_checked_at = NULL, "
            "handed_to = NULL, completed_at = NULL WHERE id = :p"
        ),
        {"pt": partner_id, "d": day, "p": parcel_id},
    )
    proofs = conn.execute(
        text("DELETE FROM parcel_photos WHERE parcel_id = :p RETURNING file_name"), {"p": parcel_id}
    ).scalars().all()
    photo_store.remove_after_commit(conn, proofs)
    audit.log(conn, "parcel_reassigned", now, None, None,
              {"partner_user_id": str(user.id), "delivery_date": day.isoformat(), "from_status": row.status},
              house_id=row.house_id, parcel_id=parcel_id)
    return f"Parcel {parcel_id} assigned to {masked(partner_phone)} on {day.isoformat()} (open again)."


def list_parcels(conn: Connection, date: str | None, now: dt.datetime) -> str:
    """One line per parcel of that day: no addresses, no points, last 4 digits only."""
    day = _date(date, now)
    rows = conn.execute(
        text(
            "SELECT p.id, h.house_code, p.recipient_name, right(u.phone_e164, 4) AS last4, "
            "  p.status::text AS status, p.access_ends_at "
            "FROM parcels p JOIN houses h ON h.id = p.house_id "
            "JOIN delivery_partners d ON d.id = p.assigned_partner_id JOIN users u ON u.id = d.user_id "
            "WHERE p.delivery_date = :d ORDER BY h.house_code, p.created_at"
        ),
        {"d": day},
    ).all()
    lines = [f"Parcels on {day.isoformat()}: {len(rows)}"]
    for r in rows:
        status = r.status if r.status != "assigned" or r.access_ends_at is None else "assigned (ended)"
        lines.append(f"  {r.id}  {r.house_code}  {r.recipient_name}  partner ****{r.last4}  {status}")
    return "\n".join(lines)


def _parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="python -m app.manage", description="GEOPOST server console")
    sub = p.add_subparsers(dest="command", required=True)
    a = sub.add_parser("add-partner", help="approve a delivery partner")
    a.add_argument("--phone", required=True)
    a.add_argument("--name", required=True)
    a.add_argument("--hub", required=True)
    for cmd in ("block-partner", "unblock-partner"):
        sub.add_parser(cmd).add_argument("--phone", required=True)
    ad = sub.add_parser("add-admin", help="add a pilot-team admin")
    ad.add_argument("--phone", required=True)
    ad.add_argument("--name", required=True)
    vh = sub.add_parser("verify-house", help="set a house's verification status")
    vh.add_argument("--code", required=True)
    vh.add_argument("--status", required=True, choices=HOUSE_STATUSES)
    cp = sub.add_parser("clean-photos", help="remove photo files without rows, rows without files "
                        "and expired proof photos")
    cp.add_argument("--dry-run", action="store_true", help="only count, change nothing")
    ap = sub.add_parser("add-parcel", help="assign a new parcel to an approved partner")
    ap.add_argument("--house", required=True)
    ap.add_argument("--partner-phone", required=True)
    ap.add_argument("--recipient", required=True)
    ap.add_argument("--date", help="YYYY-MM-DD, default today in Asia/Kolkata")
    rp = sub.add_parser("reassign-parcel", help="give an open or problem parcel to a partner again")
    rp.add_argument("--parcel", required=True)
    rp.add_argument("--partner-phone", required=True)
    rp.add_argument("--date", help="YYYY-MM-DD, default today in Asia/Kolkata")
    lp = sub.add_parser("list-parcels", help="list the parcels of a day")
    lp.add_argument("--date", help="YYYY-MM-DD, default today in Asia/Kolkata")
    return p


def run(conn: Connection, argv: list[str], now: dt.datetime) -> str:
    args = _parser().parse_args(argv)
    if args.command == "add-partner":
        return add_partner(conn, args.phone, args.name, args.hub, now)
    if args.command == "block-partner":
        return block_partner(conn, args.phone, now)
    if args.command == "unblock-partner":
        return unblock_partner(conn, args.phone, now)
    if args.command == "clean-photos":
        return clean_photos(conn, now, args.dry_run)
    if args.command == "verify-house":
        return verify_house(conn, args.code, args.status, now)
    if args.command == "add-parcel":
        return add_parcel(conn, args.house, args.partner_phone, args.recipient, args.date, now)
    if args.command == "reassign-parcel":
        return reassign_parcel(conn, args.parcel, args.partner_phone, args.date, now)
    if args.command == "list-parcels":
        return list_parcels(conn, args.date, now)
    return add_admin(conn, args.phone, args.name, now)


def main(argv: list[str] | None = None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    _parser().parse_args(argv)  # usage errors before any check or database work
    try:
        check_allowed()
        with transaction() as conn:  # photo files go only after the commit
            print(run(conn, argv, utc_now()))
    except ManageError as exc:
        print(exc, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
