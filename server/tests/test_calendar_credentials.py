from app.calendar.credentials import credentials_from_refresh_token
from app.config import settings


def test_builds_credentials_with_no_access_token_yet():
    creds = credentials_from_refresh_token("a-refresh-token")

    assert creds.refresh_token == "a-refresh-token"
    assert creds.token is None
    assert creds.client_id == settings.google_client_id
    assert creds.client_secret == settings.google_client_secret
    assert creds.token_uri == "https://oauth2.googleapis.com/token"
