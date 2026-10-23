from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_missing_authorization_header_is_rejected():
    response = client.post("/auth/google-token", json={"refresh_token": "x"})
    assert response.status_code == 422  # Header(...) is required


def test_non_bearer_authorization_is_rejected():
    response = client.post(
        "/auth/google-token",
        json={"refresh_token": "x"},
        headers={"Authorization": "Basic abc"},
    )
    assert response.status_code == 401


@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_invalid_session_token_is_rejected(mock_verify):
    mock_verify.side_effect = ValueError("Invalid or expired session.")
    response = client.post(
        "/auth/google-token",
        json={"refresh_token": "x"},
        headers={"Authorization": "Bearer bad-token"},
    )
    assert response.status_code == 401


@patch("app.routes.auth.save_refresh_token", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_valid_session_stores_the_refresh_token(mock_verify, mock_save):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}

    response = client.post(
        "/auth/google-token",
        json={"refresh_token": "a-google-refresh-token"},
        headers={"Authorization": "Bearer good-token"},
    )

    assert response.status_code == 200
    mock_save.assert_awaited_once_with("user_1", "a-google-refresh-token")
