"""Supabase-backed auth: verifies the client's session JWT. The client signs
in with Google through Supabase (requesting the calendar.events scope), so a
verified session is also how we know which Google account to act on.
"""

from supabase import AsyncClient, create_async_client

from app.config import settings

_client: AsyncClient | None = None


async def get_supabase_client() -> AsyncClient:
    """A process-wide Supabase client authenticated as the service role, so
    it can verify any user's session and bypass RLS for server-side writes.
    """
    global _client
    if _client is None:
        _client = await create_async_client(settings.supabase_url, settings.supabase_service_role_key)
    return _client


async def verify_session(access_token: str) -> dict:
    """Return {"id", "email"} for a client-supplied session token, or raise."""
    client = await get_supabase_client()
    response = await client.auth.get_user(access_token)
    if response is None:
        raise ValueError("Invalid or expired session.")
    return {"id": response.user.id, "email": response.user.email}
