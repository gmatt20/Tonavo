from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)
_HEADERS = {"Authorization": "Bearer good-token"}


@patch("app.routes.history.store.list_entries", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_list_history_returns_the_callers_entries(mock_verify, mock_list):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_list.return_value = [
        {
            "id": "entry_1",
            "created_at": "2026-11-01T00:00:00Z",
            "transcript": "Move my 3pm to Thursday",
            "summary": "Done.",
            "is_error": False,
            "undo": [],
            "undo_direction": "undo",
        }
    ]

    response = client.get("/history", headers=_HEADERS)

    assert response.status_code == 200
    assert response.json()["entries"][0]["transcript"] == "Move my 3pm to Thursday"
    mock_list.assert_called_once_with("user_1")


@patch("app.routes.history.store.insert_entry", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_create_entry_inserts_scoped_to_the_caller(mock_verify, mock_insert):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_insert.return_value = {
        "id": "entry_1",
        "created_at": "2026-11-01T00:00:00Z",
        "transcript": "Move my 3pm to Thursday",
        "summary": "Done.",
        "is_error": False,
        "undo": [{"type": "update_event", "event_id": "evt_1"}],
        "undo_direction": "undo",
    }

    response = client.post(
        "/history",
        json={
            "transcript": "Move my 3pm to Thursday",
            "summary": "Done.",
            "undo": [{"type": "update_event", "event_id": "evt_1"}],
        },
        headers=_HEADERS,
    )

    assert response.status_code == 200
    assert response.json()["id"] == "entry_1"
    mock_insert.assert_called_once_with(
        "user_1", "Move my 3pm to Thursday", "Done.", False, [{"type": "update_event", "event_id": "evt_1"}], None
    )


@patch("app.routes.history.store.insert_entry", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_create_entry_passes_through_the_conversation_id_when_given(mock_verify, mock_insert):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_insert.return_value = {
        "id": "entry_1",
        "created_at": "2026-11-01T00:00:00Z",
        "transcript": "Move my 3pm to Thursday",
        "summary": "Done.",
        "is_error": False,
        "undo": [],
        "undo_direction": "undo",
        "conversation_id": "11111111-1111-1111-1111-111111111111",
    }

    response = client.post(
        "/history",
        json={
            "transcript": "Move my 3pm to Thursday",
            "summary": "Done.",
            "conversation_id": "11111111-1111-1111-1111-111111111111",
        },
        headers=_HEADERS,
    )

    assert response.status_code == 200
    assert response.json()["conversation_id"] == "11111111-1111-1111-1111-111111111111"
    mock_insert.assert_called_once_with(
        "user_1", "Move my 3pm to Thursday", "Done.", False, [], "11111111-1111-1111-1111-111111111111"
    )


@patch("app.routes.history.store.update_undo", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_update_entry_undo_scopes_to_the_caller(mock_verify, mock_update):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_update.return_value = {
        "id": "entry_1",
        "created_at": "2026-11-01T00:00:00Z",
        "transcript": "Move my 3pm to Thursday",
        "summary": "Done.",
        "is_error": False,
        "undo": [{"type": "delete_event", "event_id": "evt_new"}],
        "undo_direction": "redo",
    }

    response = client.patch(
        "/history/entry_1",
        json={"undo": [{"type": "delete_event", "event_id": "evt_new"}], "undo_direction": "redo"},
        headers=_HEADERS,
    )

    assert response.status_code == 200
    assert response.json()["undo_direction"] == "redo"
    mock_update.assert_called_once_with(
        "user_1", "entry_1", [{"type": "delete_event", "event_id": "evt_new"}], "redo"
    )


@patch("app.routes.history.store.update_undo", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_update_entry_undo_404s_when_the_entry_is_not_found(mock_verify, mock_update):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_update.return_value = None

    response = client.patch(
        "/history/missing", json={"undo": [], "undo_direction": "undo"}, headers=_HEADERS
    )

    assert response.status_code == 404


@patch("app.routes.history.store.delete_entry", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_delete_entry_scopes_to_the_caller(mock_verify, mock_delete):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}

    response = client.delete("/history/entry_1", headers=_HEADERS)

    assert response.status_code == 200
    assert response.json() == {"status": "deleted"}
    mock_delete.assert_called_once_with("user_1", "entry_1")


@patch("app.routes.history.store.clear_history", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_clear_history_scopes_to_the_caller(mock_verify, mock_clear):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}

    response = client.delete("/history", headers=_HEADERS)

    assert response.status_code == 200
    assert response.json() == {"status": "cleared"}
    mock_clear.assert_called_once_with("user_1")
