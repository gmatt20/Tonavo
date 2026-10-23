"""Stores each user's Google OAuth refresh token so the server can act on
their Calendar when they aren't actively signed in. The client obtains this
token once, from the Supabase session after Google sign-in, and hands it to
us via POST /auth/google-token; see db/user_google_tokens.sql for the table.
"""

from app.auth.supabase import get_supabase_client

_TABLE = "user_google_tokens"


async def save_refresh_token(user_id: str, refresh_token: str) -> None:
    client = await get_supabase_client()
    await client.table(_TABLE).upsert({"user_id": user_id, "refresh_token": refresh_token}).execute()


async def get_refresh_token(user_id: str) -> str | None:
    client = await get_supabase_client()
    result = await client.table(_TABLE).select("refresh_token").eq("user_id", user_id).execute()
    return result.data[0]["refresh_token"] if result.data else None
