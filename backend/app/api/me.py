"""/api/v1/me: the signed-in user. Never the full phone number."""

from fastapi import APIRouter

from app.auth.common import last4
from app.auth.deps import SignedIn

router = APIRouter(tags=["me"])


@router.get("/me")
def me(user: SignedIn):
    return {
        "id": str(user.id),
        "role": user.role,
        "display_name": user.display_name,
        "phone_last4": last4(user.phone),
    }
