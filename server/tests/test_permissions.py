from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient
from google.auth.exceptions import RefreshError

from app.auth.permissions import classify, permission_status
from app.main import app

client = TestClient(app)

EVENTS = "https://www.googleapis.com/auth/calendar.events"
LIST_READONLY = "https://www.googleapis.com/auth/calendar.calendarlist.readonly"
FULL_CALENDAR = "https://www.googleapis.com/auth/calendar"


def test_both_permissions_granted_means_nothing_is_missing():
    assert classify({EVENTS, LIST_READONLY, "openid"}) == (["calendar_events", "calendar_list"], [])


def test_unticking_one_permission_names_exactly_that_one():
    assert classify({EVENTS}) == (["calendar_events"], ["calendar_list"])
    assert classify({LIST_READONLY}) == (["calendar_list"], ["calendar_events"])


def test_a_broader_grant_satisfies_both_requirements():
    assert classify({FULL_CALENDAR}) == (["calendar_events", "calendar_list"], [])


def test_no_calendar_scopes_at_all_misses_everything():
    assert classify({"openid", "email"}) == ([], ["calendar_events", "calendar_list"])


@patch("app.auth.permissions.get_refresh_token", new_callable=AsyncMock, return_value=None)
async def test_a_user_with_no_stored_token_is_not_connected(_):
    status = await permission_status("user_1")
    assert status == {"connected": False, "granted": [], "missing": ["calendar_events", "calendar_list"]}


@patch("app.auth.permissions._read_scopes", side_effect=RefreshError("invalid_grant"))
@patch("app.auth.permissions.get_refresh_token", new_callable=AsyncMock, return_value="token")
async def test_a_revoked_token_reads_as_not_connected(_get, _read):
    assert (await permission_status("user_1"))["connected"] is False


@patch("app.auth.permissions._read_scopes", return_value={EVENTS})
@patch("app.auth.permissions.get_refresh_token", new_callable=AsyncMock, return_value="token")
async def test_a_live_token_reports_what_it_really_carries(_get, _read):
    status = await permission_status("user_1")
    assert status == {"connected": True, "granted": ["calendar_events"], "missing": ["calendar_list"]}


def test_the_route_requires_a_signed_in_user():
    assert client.get("/auth/permissions").status_code == 422


@patch("app.routes.auth.permission_status", new_callable=AsyncMock)
@patch("app.auth.dependencies.verify_session", new_callable=AsyncMock)
def test_the_route_returns_the_users_own_status(mock_verify, mock_status):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_status.return_value = {"connected": True, "granted": ["calendar_events"], "missing": ["calendar_list"]}
    response = client.get("/auth/permissions", headers={"Authorization": "Bearer good"})
    assert response.status_code == 200
    assert response.json()["missing"] == ["calendar_list"]
    mock_status.assert_awaited_once_with("user_1")
