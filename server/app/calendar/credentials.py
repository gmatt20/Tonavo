"""Builds Google API credentials from a stored refresh token. No access
token is needed up front — google-auth mints one on first use and silently
refreshes it again whenever it expires.
"""

from google.oauth2.credentials import Credentials

from app.config import settings

_TOKEN_URI = "https://oauth2.googleapis.com/token"


def credentials_from_refresh_token(refresh_token: str) -> Credentials:
    return Credentials(
        token=None,
        refresh_token=refresh_token,
        client_id=settings.google_client_id,
        client_secret=settings.google_client_secret,
        token_uri=_TOKEN_URI,
    )
