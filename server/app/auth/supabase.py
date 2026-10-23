"""Supabase-backed auth: verifies the client's session JWT and stores each
user's Google OAuth refresh token so the server can act on their calendar.
"""

from supabase import Client, create_client

from app.config import settings


def get_supabase_client() -> Client:
    return create_client(settings.supabase_url, settings.supabase_service_role_key)


def verify_session(access_token: str) -> dict:
    """Return the Supabase user for a client-supplied session token, or raise."""
    client = get_supabase_client()
    response = client.auth.get_user(access_token)
    if response.user is None:
        raise ValueError("Invalid or expired session.")
    return {"id": response.user.id, "email": response.user.email}
