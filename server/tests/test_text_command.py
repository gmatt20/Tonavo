"""POST /commands/text — the typed equivalent of /ws/voice. Exercises the
route's own wiring (auth, calendar-connection errors, response shape);
app/main.py's _resolve_command already covers the shared pipeline itself in
tests/test_voice_session_handshake.py.
"""

from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

from fastapi.testclient import TestClient
from googleapiclient.errors import HttpError

from app.calendar.google_calendar import NoLinkedGoogleAccount
from app.main import app
from app.schemas.actions import CreateEvent, EventDetails, IntentResult

NOW = datetime(2026, 11, 1, 15, 0, tzinfo=timezone.utc)
LATER = datetime(2026, 11, 1, 16, 0, tzinfo=timezone.utc)


def test_text_command_requires_an_authorization_header():
    response = TestClient(app).post("/commands/text", json={"transcript": "what's today"})
    assert response.status_code == 422


@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_text_command_rejects_an_invalid_session_token(mock_verify):
    mock_verify.side_effect = ValueError("Invalid or expired session.")

    response = TestClient(app).post(
        "/commands/text", json={"transcript": "what's today"}, headers={"Authorization": "Bearer bad"}
    )

    assert response.status_code == 401


@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_text_command_reports_no_linked_google_account(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.side_effect = NoLinkedGoogleAccount("Connect Google Calendar first.")

    response = TestClient(app).post(
        "/commands/text", json={"transcript": "what's today"}, headers={"Authorization": "Bearer good"}
    )

    assert response.status_code == 409


@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_text_command_reports_calendar_api_errors_cleanly(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    resp = SimpleNamespace(status=403, reason="Forbidden")
    content = b'{"error": {"message": "Calendar API has not been used in this project."}}'
    mock_for_user.side_effect = HttpError(resp, content)

    response = TestClient(app).post(
        "/commands/text", json={"transcript": "what's today"}, headers={"Authorization": "Bearer good"}
    )

    assert response.status_code == 502


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
@patch("app.main.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_text_command_resolves_through_the_same_pipeline_as_voice(
    mock_verify, mock_for_user, mock_fetch_context, mock_parse
):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = MagicMock()
    calendar.apply.return_value = {"undo": {"type": "delete_event", "event_id": "evt_new"}}
    mock_for_user.return_value = calendar
    mock_fetch_context.return_value = ({"events": []}, set())
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Focus time", start=NOW, end=LATER))
    mock_parse.return_value = IntentResult(transcript="book focus time", actions=[action], reply="Booked it.")

    response = TestClient(app).post(
        "/commands/text",
        json={"transcript": "book focus time", "timezone": "America/Los_Angeles"},
        headers={"Authorization": "Bearer good"},
    )

    assert response.status_code == 200
    body = response.json()
    assert body["type"] == "actions"
    assert body["transcript"] == "book focus time"
    assert body["reply"] == "Booked it."
    assert body["actions"][0]["status"] == "applied"
    mock_parse.assert_awaited_once()
    assert mock_parse.call_args.args[2] == "America/Los_Angeles"


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
@patch("app.main.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_text_command_passes_the_displayed_calendar_view_through(
    mock_verify, mock_for_user, mock_fetch_context, mock_parse
):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.return_value = MagicMock()
    mock_fetch_context.return_value = ({"events": []}, set())
    mock_parse.return_value = IntentResult(transcript="that meeting", actions=[], reply="Which one?")

    response = TestClient(app).post(
        "/commands/text",
        json={
            "transcript": "that meeting",
            "calendar_view": {
                "mode": "week", "window_start": NOW.isoformat(), "window_end": LATER.isoformat(),
            },
        },
        headers={"Authorization": "Bearer good"},
    )

    assert response.status_code == 200
    passed_calendar_view = mock_parse.call_args.args[4]
    assert passed_calendar_view.mode == "week"


@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_text_command_rejects_an_empty_transcript(mock_verify):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}

    response = TestClient(app).post(
        "/commands/text", json={"transcript": ""}, headers={"Authorization": "Bearer good"}
    )

    assert response.status_code == 422


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
@patch("app.main.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_text_command_is_refused_with_retry_after_once_the_budget_is_spent(
    mock_verify, mock_for_user, mock_fetch_context, mock_parse, monkeypatch
):
    from app import rate_limit

    monkeypatch.setattr(rate_limit, "command_limiter", rate_limit.RateLimiter(rate_limit.Quota(1, rate_limit.timedelta(hours=1))))
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.return_value = MagicMock()
    mock_fetch_context.return_value = ({"events": []}, set())
    mock_parse.return_value = IntentResult(transcript="hi", actions=[], reply="Hello.")
    client = TestClient(app)
    headers = {"Authorization": "Bearer good"}

    first = client.post("/commands/text", json={"transcript": "hi"}, headers=headers)
    second = client.post("/commands/text", json={"transcript": "hi"}, headers=headers)

    assert first.status_code == 200
    assert second.status_code == 429
    assert int(second.headers["Retry-After"]) > 0
    assert "Try again in" in second.json()["detail"]
    mock_parse.assert_awaited_once()  # the refused one never reached the model


@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_a_command_that_fails_before_the_paid_step_costs_no_budget(mock_verify, mock_for_user):
    from app.rate_limit import command_limiter

    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.side_effect = NoLinkedGoogleAccount("Connect Google Calendar first.")

    TestClient(app).post("/commands/text", json={"transcript": "hi"}, headers={"Authorization": "Bearer good"})

    assert command_limiter._hits == {}


@patch("app.main.CommandUsage.log")
@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
@patch("app.main.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_every_text_command_is_logged_even_when_it_fails(
    mock_verify, mock_for_user, mock_fetch_context, mock_parse, mock_log
):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.return_value = MagicMock()
    mock_fetch_context.return_value = ({"events": []}, set())
    mock_parse.side_effect = RuntimeError("model down")

    response = TestClient(app).post(
        "/commands/text", json={"transcript": "hi"}, headers={"Authorization": "Bearer good"}
    )

    assert response.status_code == 500
    mock_log.assert_called_once()


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
@patch("app.main.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_the_calendar_is_read_in_the_users_zone(mock_verify, mock_for_user, mock_fetch_context, mock_parse):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.return_value = MagicMock()
    mock_fetch_context.return_value = ({"events": []}, set())
    mock_parse.return_value = IntentResult(transcript="hi", actions=[], reply="Hello.")

    TestClient(app).post(
        "/commands/text",
        json={"transcript": "hi", "timezone": "America/Los_Angeles"},
        headers={"Authorization": "Bearer good"},
    )

    assert mock_fetch_context.call_args.args[2] == "America/Los_Angeles"
