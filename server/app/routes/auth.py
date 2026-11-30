"""Calendar-token registration and authenticated Tonavo account removal."""

from fastapi import APIRouter, Depends, HTTPException
from supabase_auth.errors import AuthError

from app.auth.account import delete_account
from pydantic import BaseModel

from app.auth.dependencies import current_user
from app.auth.google_tokens import save_refresh_token
from app.auth.permissions import permission_status

router = APIRouter(prefix="/auth", tags=["auth"])


class GoogleTokenPayload(BaseModel):
    refresh_token: str


@router.post("/google-token")
async def store_google_token(payload: GoogleTokenPayload, user: dict = Depends(current_user)) -> dict:
    await save_refresh_token(user["id"], payload.refresh_token)
    return {"status": "ok"}


@router.get("/permissions")
async def google_permissions(user: dict = Depends(current_user)) -> dict:
    """Which Google permissions the user granted — so the app can name what is
    missing when someone unticks one on Google's consent screen."""
    return await permission_status(user["id"])


@router.delete("/account")
async def remove_account(user: dict = Depends(current_user)) -> dict:
    try:
        # No caller-supplied ID: a session can delete only its own account.
        await delete_account(user["id"])
    except AuthError as exc:
        raise HTTPException(status_code=502, detail="Could not delete your Tonavo account. Please try again.") from exc
    return {"status": "deleted"}
