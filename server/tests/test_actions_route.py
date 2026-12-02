from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

from fastapi.testclient import TestClient
from googleapiclient.errors import HttpError

from app.calendar.google_calendar import NoLinkedGoogleAccount
from app.main import app

client = TestClient(app)

_HEADERS = {"Authorization": "Bearer good-token"}
_CREATE_EVENT = {
    "type": "create_event",
    "confidence": 0.9,
    "event": {"title": "Focus time", "start": "2026-11-01T15:00:00Z", "end": "2026-11-01T16:00:00Z"},
}
_DELETE_EVENT = {"type": "delete_event", "confidence": 0.9, "event_id": "evt_1"}


@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_create_event_applies_without_checking_existing_events(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = mock_for_user.return_value
    calendar.apply = MagicMock(return_value={"undo": {"type": "delete_event", "event_id": "evt_new"}})

    response = client.post("/actions/confirm", json={"action": _CREATE_EVENT}, headers=_HEADERS)

    assert response.status_code == 200
    assert response.json() == {"status": "applied", "undo": {"type": "delete_event", "event_id": "evt_new"}}
    calendar.apply.assert_called_once()


@patch("app.routes.actions.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_delete_event_applies_when_the_event_still_exists(mock_verify, mock_for_user, mock_fetch_context):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_fetch_context.return_value = ({}, {"evt_1"})
    calendar = mock_for_user.return_value
    calendar.apply = MagicMock(return_value={"undo": {"type": "restore_event", "event": {}}})

    response = client.post("/actions/confirm", json={"action": _DELETE_EVENT}, headers=_HEADERS)

    assert response.status_code == 200
    assert response.json()["status"] == "applied"


@patch("app.routes.actions.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_delete_event_is_rejected_when_the_event_is_gone(mock_verify, mock_for_user, mock_fetch_context):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_fetch_context.return_value = ({}, {"evt_other"})
    calendar = mock_for_user.return_value

    response = client.post("/actions/confirm", json={"action": _DELETE_EVENT}, headers=_HEADERS)

    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "rejected"
    assert "evt_1" in body["reason"]
    calendar.apply.assert_not_called()


@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_a_failed_write_is_reported_cleanly(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = mock_for_user.return_value
    resp = SimpleNamespace(status=404, reason="Not Found")
    calendar.apply = MagicMock(side_effect=HttpError(resp, b'{"error": {"message": "not found"}}'))

    response = client.post("/actions/confirm", json={"action": _CREATE_EVENT}, headers=_HEADERS)

    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "failed"
    assert "not found" in body["reason"]


@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_no_linked_google_account_is_reported_cleanly(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.side_effect = NoLinkedGoogleAccount("No Google account linked for user user_1.")

    response = client.post("/actions/confirm", json={"action": _CREATE_EVENT}, headers=_HEADERS)

    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "failed"
    assert "No Google account linked" in body["reason"]


@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_undo_runs_the_inverse_operation_and_returns_its_own_redo(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = mock_for_user.return_value
    calendar.undo = MagicMock(return_value={"undo": {"type": "restore_event", "event": {}}})

    response = client.post(
        "/actions/undo", json={"undo": {"type": "delete_event", "event_id": "evt_new"}}, headers=_HEADERS
    )

    assert response.status_code == 200
    assert response.json() == {"status": "applied", "undo": {"type": "restore_event", "event": {}}}
    calendar.undo.assert_called_once()


@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_a_failed_undo_is_reported_cleanly(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = mock_for_user.return_value
    resp = SimpleNamespace(status=404, reason="Not Found")
    calendar.undo = MagicMock(side_effect=HttpError(resp, b'{"error": {"message": "not found"}}'))

    response = client.post(
        "/actions/undo", json={"undo": {"type": "delete_event", "event_id": "evt_new"}}, headers=_HEADERS
    )

    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "failed"
    assert "not found" in body["reason"]


@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_undo_with_no_linked_google_account_is_reported_cleanly(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.side_effect = NoLinkedGoogleAccount("No Google account linked for user user_1.")

    response = client.post(
        "/actions/undo", json={"undo": {"type": "delete_event", "event_id": "evt_new"}}, headers=_HEADERS
    )

    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "failed"
    assert "No Google account linked" in body["reason"]


@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_apply_plan_books_the_whole_week_as_one_unit(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = mock_for_user.return_value
    undo = {"type": "delete_plan", "calendar_id": "primary", "event_ids": ["e1"], "blocks": []}
    calendar.apply_plan = MagicMock(return_value={"undo": undo})

    response = client.post(
        "/actions/apply-plan",
        json={"blocks": [
            {"title": "Gym", "start": "2026-11-17T18:00:00Z", "end": "2026-11-17T19:00:00Z"},
        ]},
        headers=_HEADERS,
    )

    assert response.status_code == 200
    assert response.json() == {"status": "applied", "undo": undo}
    calendar.apply_plan.assert_called_once()


@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_confirming_a_repeating_event_books_it_in_the_users_zone(mock_verify, mock_for_user):
    # The action came back from the client with only a "-08:00" offset; the
    # zone sent alongside is what lets Google expand the repeat correctly.
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = mock_for_user.return_value
    calendar.apply = MagicMock(return_value={"undo": {"type": "delete_event", "event_id": "evt_new"}})
    weekly = {
        "type": "create_event",
        "confidence": 0.9,
        "event": {
            "title": "Class", "start": "2026-12-08T16:00:00-08:00", "end": "2026-12-08T19:00:00-08:00",
            "recurrence": "RRULE:FREQ=WEEKLY;BYDAY=TU",
        },
    }

    response = client.post(
        "/actions/confirm", json={"action": weekly, "timezone": "America/Los_Angeles"}, headers=_HEADERS
    )

    assert response.status_code == 200
    applied = calendar.apply.call_args.args[0]
    assert applied.event.start.tzinfo.key == "America/Los_Angeles"
    assert applied.event.start.hour == 16  # the same wall-clock time, not shifted


@patch("app.routes.actions.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_confirm_still_works_from_a_client_that_sends_no_zone(mock_verify, mock_for_user):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    calendar = mock_for_user.return_value
    calendar.apply = MagicMock(return_value={"undo": {"type": "delete_event", "event_id": "evt_new"}})

    response = client.post("/actions/confirm", json={"action": _CREATE_EVENT}, headers=_HEADERS)

    assert response.status_code == 200
