from unittest.mock import AsyncMock, MagicMock, patch

from app.auth import google_tokens


def _mock_client() -> MagicMock:
    client = MagicMock()
    client.table.return_value.upsert.return_value.execute = AsyncMock()
    client.table.return_value.select.return_value.eq.return_value.execute = AsyncMock()
    return client


@patch("app.auth.google_tokens.get_supabase_client", new_callable=AsyncMock)
async def test_save_refresh_token_upserts_by_user_id(mock_get_client):
    client = _mock_client()
    mock_get_client.return_value = client

    await google_tokens.save_refresh_token("user_1", "refresh-abc")

    client.table.assert_called_once_with("user_google_tokens")
    client.table.return_value.upsert.assert_called_once_with(
        {"user_id": "user_1", "refresh_token": "refresh-abc"}
    )


@patch("app.auth.google_tokens.get_supabase_client", new_callable=AsyncMock)
async def test_get_refresh_token_returns_none_when_missing(mock_get_client):
    client = _mock_client()
    client.table.return_value.select.return_value.eq.return_value.execute.return_value.data = []
    mock_get_client.return_value = client

    assert await google_tokens.get_refresh_token("user_1") is None


@patch("app.auth.google_tokens.get_supabase_client", new_callable=AsyncMock)
async def test_get_refresh_token_returns_the_stored_value(mock_get_client):
    client = _mock_client()
    client.table.return_value.select.return_value.eq.return_value.execute.return_value.data = [
        {"refresh_token": "refresh-abc"}
    ]
    mock_get_client.return_value = client

    assert await google_tokens.get_refresh_token("user_1") == "refresh-abc"
