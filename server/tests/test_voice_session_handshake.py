from unittest.mock import AsyncMock, MagicMock, patch

import pytest

from app.calendar.google_calendar import NoLinkedGoogleAccount
from app.main import _authenticate, _fetch_calendar_context


async def test_authenticate_rejects_missing_token():
    with pytest.raises(ValueError):
        await _authenticate("")


@patch("app.main.verify_session", new_callable=AsyncMock)
async def test_authenticate_returns_the_verified_user(mock_verify):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}

    user = await _authenticate("good-token")

    assert user == {"id": "user_1", "email": "a@example.com"}
    mock_verify.assert_awaited_once_with("good-token")


@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
async def test_fetch_calendar_context_propagates_unlinked_account(mock_for_user):
    mock_for_user.side_effect = NoLinkedGoogleAccount("no account")

    with pytest.raises(NoLinkedGoogleAccount):
        await _fetch_calendar_context("user_1")


@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
async def test_fetch_calendar_context_builds_context_from_real_events(mock_for_user):
    calendar = mock_for_user.return_value
    # list_events is a sync method (run via asyncio.to_thread), not async —
    # AsyncMock.return_value otherwise auto-creates async child attributes.
    calendar.list_events = MagicMock(return_value=[{"id": "evt_1"}, {"id": "evt_2"}])

    calendar_context, existing_event_ids = await _fetch_calendar_context("user_1")

    assert "events" in calendar_context and "now" in calendar_context
    assert existing_event_ids == {"evt_1", "evt_2"}
