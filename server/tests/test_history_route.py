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
