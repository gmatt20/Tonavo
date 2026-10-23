from unittest.mock import AsyncMock, patch

import pytest

from app.calendar.google_calendar import GoogleCalendarClient, NoLinkedGoogleAccount


@patch("app.calendar.google_calendar.get_refresh_token", new_callable=AsyncMock)
async def test_for_user_raises_when_no_token_is_stored(mock_get_token):
    mock_get_token.return_value = None

    with pytest.raises(NoLinkedGoogleAccount):
        await GoogleCalendarClient.for_user("user_1")


@patch("app.calendar.google_calendar.build")
@patch("app.calendar.google_calendar.get_refresh_token", new_callable=AsyncMock)
async def test_for_user_builds_a_client_from_the_stored_token(mock_get_token, mock_build):
    mock_get_token.return_value = "a-refresh-token"

    client = await GoogleCalendarClient.for_user("user_1", calendar_id="primary")

    assert isinstance(client, GoogleCalendarClient)
    _, kwargs = mock_build.call_args
    assert kwargs["credentials"].refresh_token == "a-refresh-token"
