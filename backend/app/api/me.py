"""/api/v1/me: the signed-in user (never the full phone number), and account
deletion (Google Play / DPDP).
"""

import datetime as dt
from typing import Annotated

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel
from sqlalchemy import Connection, text

from app.auth import audit, passwords
from app.auth.common import error, get_now, last4, phone_key
from app.auth.deps import SignedIn
from app.db import get_db
from app.houses import photo_store

router = APIRouter(tags=["me"])


@router.get("/me")
def me(user: SignedIn):
    return {
        "id": str(user.id),
        "role": user.role,
        "display_name": user.display_name,
        "phone_last4": last4(user.phone),
    }


class DeleteAccount(BaseModel):
    password: str


@router.delete("/me", status_code=204)
def delete_me(
    body: DeleteAccount,
    user: SignedIn,
    conn: Annotated[Connection, Depends(get_db)],
    now: Annotated[dt.datetime, Depends(get_now)],
):
    """Delete the account and its data, all in this request's one transaction."""
    if user.role == "admin":
        return error(403, "wrong_role")  # admins are removed with app.manage later
    if not passwords.verify_password(user.password_hash, body.password):
        return error(400, "wrong_current_password")
    u = {"u": user.id}

    if user.role == "resident":
        # Their houses go, with household members, parcels and photo rows (ON DELETE
        # CASCADE); access_log links to those houses and parcels turn NULL. The photo
        # files are removed after the transaction commits (B3).
        photo_files = conn.execute(
            text("SELECT p.file_name FROM house_photos p JOIN houses h ON h.id = p.house_id "
                 "WHERE h.owner_user_id = :u UNION ALL "
                 "SELECT f.file_name FROM parcel_photos f JOIN parcels pc ON pc.id = f.parcel_id "
                 "JOIN houses h ON h.id = pc.house_id WHERE h.owner_user_id = :u"), u,  # + proof photos (B4)
        ).scalars().all()
        conn.execute(text("DELETE FROM houses WHERE owner_user_id = :u"), u)
        photo_store.remove_after_commit(conn, photo_files)
        conn.execute(text("DELETE FROM household_members WHERE user_id = :u"), u)
    elif user.role == "delivery_partner":
        # Parcels stay (business record) but lead only to a blocked partner row
        # whose user is a tombstone: no name, no phone.
        conn.execute(text("UPDATE delivery_partners SET status = 'blocked' WHERE user_id = :u"), u)

    # Sessions, codes and tickets go. (auth_attempts keep only hashes and expire
    # within 2 days; they stay so deleting an account cannot reset rate limits.)
    conn.execute(text("DELETE FROM sessions WHERE user_id = :u"), u)
    if user.phone:
        p_key = phone_key(user.phone)
        conn.execute(text("DELETE FROM otp_codes WHERE phone_hash = :p"), {"p": p_key})
        conn.execute(text("DELETE FROM auth_tickets WHERE user_id = :u OR phone_hash = :p"), {**u, "p": p_key})
    else:
        conn.execute(text("DELETE FROM auth_tickets WHERE user_id = :u"), u)

    # The log keeps time, role and action, but no longer points at the person.
    conn.execute(text("UPDATE access_log SET actor_user_id = NULL WHERE actor_user_id = :u"), u)
    conn.execute(
        text(
            "UPDATE users SET status = 'deleted', phone_e164 = NULL, password_hash = NULL, "
            "display_name = NULL, updated_at = now() WHERE id = :u"
        ),
        u,
    )
    audit.log(conn, "account_deleted", now, None, user.role)
    return Response(status_code=204)
