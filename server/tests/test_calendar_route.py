from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

from fastapi.testclient import TestClient
from googleapiclient.errors import HttpError

from app.calendar.google_calendar import NoLinkedGoogleAccount
from app.main import app

client = TestClient(app)

_HEADERS = {"Authorization": "Bearer good-token"}
_PARAMS = {"start": "2026-11-01T00:00:00Z", "end": "2026-11-08T00:00:00Z"}


@patch("app.routes.calendar.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_preview_returns_the_real_events_in_the_window(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = mock_for_user.return_value
    calendar.list_events = MagicMock(return_value=[{"id": "evt_1", "summary": "Standup"}])

    response = client.get("/calendar/preview", params=_PARAMS, headers=_HEADERS)

    assert response.status_code == 200
    assert response.json() == {"events": [{"id": "evt_1", "summary": "Standup"}]}


@patch("app.routes.calendar.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_preview_reports_no_linked_account_cleanly(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.side_effect = NoLinkedGoogleAccount("No Google account linked for user user_1.")

    response = client.get("/calendar/preview", params=_PARAMS, headers=_HEADERS)

    assert response.status_code == 409
    assert "No Google account linked" in response.json()["detail"]


@patch("app.routes.calendar.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_preview_reports_calendar_api_errors_cleanly(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = mock_for_user.return_value
    resp = SimpleNamespace(status=403, reason="Forbidden")
    calendar.list_events = MagicMock(side_effect=HttpError(resp, b'{"error": {"message": "disabled"}}'))

    response = client.get("/calendar/preview", params=_PARAMS, headers=_HEADERS)

    assert response.status_code == 502
    assert "disabled" in response.json()["detail"]
