from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from supabase_auth.errors import AuthApiError

from app.auth.supabase import verify_session


def _mock_client(get_user: AsyncMock) -> MagicMock:
    client = MagicMock()
    client.auth.get_user = get_user
    return client


@patch("app.auth.supabase.get_supabase_client", new_callable=AsyncMock)
async def test_invalid_token_raises_value_error(mock_get_client):
    # The real SDK raises AuthApiError for a bad token, not None.
    get_user = AsyncMock(side_effect=AuthApiError("invalid JWT", status=401, code="bad_jwt"))
    mock_get_client.return_value = _mock_client(get_user)

    with pytest.raises(ValueError):
        await verify_session("garbage-token")


@patch("app.auth.supabase.get_supabase_client", new_callable=AsyncMock)
async def test_valid_token_returns_user_id_and_email(mock_get_client):
    user_response = MagicMock()
    user_response.user.id = "user_1"
    user_response.user.email = "a@example.com"
    get_user = AsyncMock(return_value=user_response)
    mock_get_client.return_value = _mock_client(get_user)

    result = await verify_session("good-token")

    assert result == {"id": "user_1", "email": "a@example.com"}
