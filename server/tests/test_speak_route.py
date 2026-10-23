from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_missing_authorization_is_rejected():
    response = client.post("/speak", json={"text": "Done."})
    assert response.status_code == 422


@patch("app.routes.speak._speaker.synthesize", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_valid_session_returns_mp3_audio(mock_verify, mock_synthesize):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_synthesize.return_value = b"\xff\xf3fake-mp3-bytes"

    response = client.post(
        "/speak",
        json={"text": "Done."},
        headers={"Authorization": "Bearer good-token"},
    )

    assert response.status_code == 200
    assert response.headers["content-type"] == "audio/mpeg"
    assert response.content == b"\xff\xf3fake-mp3-bytes"
    mock_synthesize.assert_awaited_once_with("Done.")
