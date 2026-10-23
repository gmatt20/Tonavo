"""The one auth endpoint the client needs: hand over the Google refresh token
it got from Supabase after signing in, once, so the server can act on the
user's Calendar later without them being actively signed in.
"""

from fastapi import APIRouter, Depends
from pydantic import BaseModel

from app.auth.dependencies import current_user
from app.auth.google_tokens import save_refresh_token

router = APIRouter(prefix="/auth", tags=["auth"])


class GoogleTokenPayload(BaseModel):
    refresh_token: str


@router.post("/google-token")
async def store_google_token(payload: GoogleTokenPayload, user: dict = Depends(current_user)) -> dict:
    await save_refresh_token(user["id"], payload.refresh_token)
    return {"status": "ok"}
