"""Which of the Google permissions Tonavo needs the user actually granted.

Google's consent screen lets people untick individual permissions, so a
successful sign-in does not mean Tonavo can do its job. This reads what the
stored refresh token really carries, so the app can say precisely what is
missing instead of failing with a generic error later.
"""

import asyncio

import requests
from google.auth.exceptions import RefreshError
from google.auth.transport.requests import Request

from app.auth.google_tokens import get_refresh_token
from app.calendar.credentials import credentials_from_refresh_token

_TOKENINFO_URL = "https://oauth2.googleapis.com/tokeninfo"
_AUTH = "https://www.googleapis.com/auth/"

# Each permission Tonavo needs, and every scope that satisfies it. A broader
# grant (full calendar access) covers a narrower requirement.
REQUIRED_PERMISSIONS: dict[str, set[str]] = {
    "calendar_events": {_AUTH + "calendar.events", _AUTH + "calendar"},
    "calendar_list": {
        _AUTH + "calendar.calendarlist.readonly",
        _AUTH + "calendar.calendarlist",
        _AUTH + "calendar.readonly",
        _AUTH + "calendar",
    },
}


def classify(granted_scopes: set[str]) -> tuple[list[str], list[str]]:
    """Splits the required permissions into (granted, missing) keys."""
    granted = [key for key, accepted in REQUIRED_PERMISSIONS.items() if accepted & granted_scopes]
    missing = [key for key in REQUIRED_PERMISSIONS if key not in granted]
    return granted, missing


def _read_scopes(refresh_token: str) -> set[str]:
    credentials = credentials_from_refresh_token(refresh_token)
    credentials.refresh(Request())
    response = requests.get(_TOKENINFO_URL, params={"access_token": credentials.token}, timeout=10)
    response.raise_for_status()
    return set(response.json().get("scope", "").split())


async def permission_status(user_id: str) -> dict:
    """{"connected", "granted", "missing"} for this user's stored Google token.

    `connected` is false when there is no token, or Google no longer honors it
    (the user revoked Tonavo's access from their Google account).
    """
    refresh_token = await get_refresh_token(user_id)
    if refresh_token is None:
        return {"connected": False, "granted": [], "missing": list(REQUIRED_PERMISSIONS)}
    try:
        scopes = await asyncio.to_thread(_read_scopes, refresh_token)
    except RefreshError:
        return {"connected": False, "granted": [], "missing": list(REQUIRED_PERMISSIONS)}
    granted, missing = classify(scopes)
    return {"connected": True, "granted": granted, "missing": missing}
