"""Shared FastAPI dependency for REST routes that require a signed-in user —
the websocket handshake in main.py authenticates separately since it isn't
a regular HTTP request.
"""

from fastapi import Header, HTTPException

from app.auth.supabase import verify_session


async def current_user(authorization: str = Header(...)) -> dict:
    """Verifies the "Authorization: Bearer <token>" Supabase session token
    and returns {"id", "email"} for that user.
    """
    scheme, _, token = authorization.partition(" ")
    if scheme != "Bearer" or not token:
        raise HTTPException(status_code=401, detail="Expected 'Authorization: Bearer <token>'.")
    try:
        return await verify_session(token)
    except ValueError as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc
