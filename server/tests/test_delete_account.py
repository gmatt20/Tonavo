from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from fastapi.testclient import TestClient
from supabase_auth.errors import AuthApiError

from app.auth.account import delete_account
from app.main import app


@pytest.mark.parametrize("headers, expected", [({}, 422), ({"Authorization": "Basic x"}, 401)])
def test_delete_account_requires_authentication(headers, expected):
    with patch("app.routes.auth.delete_account", AsyncMock()) as delete:
        response = TestClient(app).delete("/auth/account", headers=headers)
        assert response.status_code == expected
        delete.assert_not_awaited()


def test_invalid_session_cannot_delete_an_account():
    with (
        patch("app.auth.dependencies.verify_session", AsyncMock(side_effect=ValueError("Invalid session"))),
        patch("app.routes.auth.delete_account", AsyncMock()) as delete,
    ):
        response = TestClient(app).delete("/auth/account", headers={"Authorization": "Bearer invalid"})
        assert response.status_code == 401
        delete.assert_not_awaited()


def test_delete_targets_only_the_verified_user_even_with_a_different_supplied_id():
    with (
        patch("app.auth.dependencies.verify_session", AsyncMock(return_value={"id": "owner"})),
        patch("app.routes.auth.delete_account", AsyncMock()) as delete,
    ):
        response = TestClient(app).request(
            "DELETE", "/auth/account?user_id=someone-else", json={"user_id": "someone-else"},
            headers={"Authorization": "Bearer valid"},
        )
        assert response.status_code == 200
        assert response.json() == {"status": "deleted"}
        delete.assert_awaited_once_with("owner")


def test_provider_failure_does_not_report_success_or_expose_provider_details():
    with (
        patch("app.auth.dependencies.verify_session", AsyncMock(return_value={"id": "owner"})),
        patch("app.routes.auth.delete_account", AsyncMock(side_effect=AuthApiError("private-provider-detail", status=500, code="unexpected"))),
    ):
        response = TestClient(app).delete("/auth/account", headers={"Authorization": "Bearer valid"})
        assert response.status_code == 502
        assert "private-provider-detail" not in response.text
        assert "deleted" not in response.json().get("status", "")


async def test_hard_deletion_uses_server_admin_client_without_partial_table_deletes():
    client = MagicMock()
    client.auth.admin.delete_user = AsyncMock()
    with patch("app.auth.account.get_supabase_client", AsyncMock(return_value=client)):
        await delete_account("owner")
    client.auth.admin.delete_user.assert_awaited_once_with("owner", should_soft_delete=False)
    # The existing FK cascades remove history/tokens atomically with the
    # account. There is no partial erase before a potentially failing call.
    client.table.assert_not_called()
