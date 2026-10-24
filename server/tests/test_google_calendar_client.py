from datetime import datetime, timezone
from unittest.mock import AsyncMock, MagicMock, patch

import pytest

from app.calendar.google_calendar import GoogleCalendarClient, NoLinkedGoogleAccount
from app.schemas.actions import CreateEvent, DeleteEvent, EventDetails, UpdateEvent

NOW = datetime(2026, 11, 1, 15, 0, tzinfo=timezone.utc)
LATER = datetime(2026, 11, 1, 16, 0, tzinfo=timezone.utc)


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


def _client_with_mock_service() -> tuple[GoogleCalendarClient, MagicMock]:
    with patch("app.calendar.google_calendar.build") as mock_build:
        service = MagicMock()
        mock_build.return_value = service
        client = GoogleCalendarClient(credentials=MagicMock(), calendar_id="primary")
    return client, service


def test_apply_create_event_includes_recurrence_and_color():
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}

    action = CreateEvent(
        confidence=0.9,
        event=EventDetails(
            title="Standup",
            start=NOW,
            end=LATER,
            recurrence="RRULE:FREQ=WEEKLY;BYDAY=MO,WE",
            color_id="5",
        ),
    )

    result = client.apply(action)

    _, kwargs = service.events().insert.call_args
    body = kwargs["body"]
    assert body["summary"] == "Standup"
    assert body["recurrence"] == ["RRULE:FREQ=WEEKLY;BYDAY=MO,WE"]
    assert body["colorId"] == "5"
    assert result["undo"] == {"type": "delete_event", "event_id": "evt_new"}


def test_apply_create_event_omits_unset_recurrence_and_color():
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}

    action = CreateEvent(confidence=0.9, event=EventDetails(title="Focus time", start=NOW, end=LATER))
    client.apply(action)

    _, kwargs = service.events().insert.call_args
    assert "recurrence" not in kwargs["body"]
    assert "colorId" not in kwargs["body"]


def test_apply_update_event_only_patches_changed_fields():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "start": {"dateTime": NOW.isoformat()},
        "end": {"dateTime": LATER.isoformat()},
        "colorId": "2",
    }

    action = UpdateEvent(confidence=0.9, event_id="evt_1", color_id="7")
    result = client.apply(action)

    _, kwargs = service.events().patch.call_args
    assert kwargs["body"] == {"colorId": "7"}
    assert result["undo"] == {"type": "update_event", "event_id": "evt_1", "color_id": "2"}


def test_apply_delete_event_returns_full_event_for_undo():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {"id": "evt_1", "summary": "Old meeting"}

    action = DeleteEvent(confidence=0.9, event_id="evt_1")
    result = client.apply(action)

    service.events().delete.assert_called_with(calendarId="primary", eventId="evt_1")
    assert result["undo"] == {"type": "restore_event", "event": {"id": "evt_1", "summary": "Old meeting"}}
