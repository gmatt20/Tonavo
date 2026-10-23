"""The one auth endpoint the client needs: hand over the Google refresh token
it got from Supabase after signing in, once, so the server can act on the
user's Calendar later without them being actively signed in.
"""

from fastapi import APIRouter, Depends, Header, HTTPException
from pydantic import BaseModel

from app.auth.google_tokens import save_refresh_token
from app.auth.supabase import verify_session

router = APIRouter(prefix="/auth", tags=["auth"])


async def current_user(authorization: str = Header(...)) -> dict:
    """FastAPI dependency: verifies the "Authorization: Bearer <token>"
    Supabase session token and returns {"id", "email"} for that user.
    """
    scheme, _, token = authorization.partition(" ")
    if scheme != "Bearer" or not token:
        raise HTTPException(status_code=401, detail="Expected 'Authorization: Bearer <token>'.")
    try:
        return await verify_session(token)
    except ValueError as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc


class GoogleTokenPayload(BaseModel):
    refresh_token: str


@router.post("/google-token")
async def store_google_token(payload: GoogleTokenPayload, user: dict = Depends(current_user)) -> dict:
    await save_refresh_token(user["id"], payload.refresh_token)
    return {"status": "ok"}
