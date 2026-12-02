from unittest.mock import AsyncMock, patch

import pytest

from fastapi.testclient import TestClient

from app.config import settings
from app.main import app

client = TestClient(app)


def test_missing_authorization_is_rejected():
    response = client.post("/speak", json={"text": "Done."})
    assert response.status_code == 422


@pytest.fixture
def tts_on():
    with patch.object(settings, "tts_enabled", True):
        yield


@pytest.fixture
def tts_off():
    with patch.object(settings, "tts_enabled", False):
        yield


@patch("app.routes.speak._speaker.synthesize", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_valid_session_returns_mp3_audio(mock_verify, mock_synthesize, tts_on):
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


@patch("app.routes.speak._speaker.synthesize", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_speak_is_refused_and_nothing_is_synthesized_while_tts_is_off(mock_verify, mock_synthesize, tts_off):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}

    response = client.post(
        "/speak", json={"text": "Done."}, headers={"Authorization": "Bearer good-token"}
    )

    assert response.status_code == 403
    mock_synthesize.assert_not_awaited()


def test_tts_is_off_by_default():
    # The shipped default, whatever the local .env says.
    assert type(settings).model_fields["tts_enabled"].default is False
