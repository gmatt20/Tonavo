import asyncio
import threading
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch
from zoneinfo import ZoneInfo

import pytest
from googleapiclient.errors import HttpError

from app.calendar.google_calendar import GoogleCalendarClient, NoLinkedGoogleAccount, google_error_detail
from app.schemas.actions import Attendee, CreateEvent, DeleteEvent, EventDetails, UpdateEvent
from app.schemas.undo import UndoDeleteEvent, UndoDeletePlan, UndoRestoreEvent, UndoRestorePlan, UndoUpdateEvent

NOW = datetime(2026, 11, 1, 15, 0, tzinfo=timezone.utc)
LATER = datetime(2026, 11, 1, 16, 0, tzinfo=timezone.utc)
NOW_ZONED = datetime(2026, 11, 1, 15, 0, tzinfo=ZoneInfo("America/New_York"))
LATER_ZONED = datetime(2026, 11, 1, 16, 0, tzinfo=ZoneInfo("America/New_York"))


@patch("app.calendar.google_calendar.get_refresh_token", new_callable=AsyncMock)
async def test_for_user_raises_when_no_token_is_stored(mock_get_token):
    mock_get_token.return_value = None

    with pytest.raises(NoLinkedGoogleAccount):
        await GoogleCalendarClient.for_user("user_1")


@patch("app.calendar.google_calendar.build")
@patch("app.calendar.google_calendar.get_refresh_token", new_callable=AsyncMock)
async def test_for_user_builds_a_client_from_the_stored_token(mock_get_token, mock_build):
    mock_get_token.return_value = "a-refresh-token"

    client = await GoogleCalendarClient.for_user("user_1", calendar_id="primary")

    assert isinstance(client, GoogleCalendarClient)
    _ = client._service  # the service is built lazily on first use
    _, kwargs = mock_build.call_args
    assert kwargs["credentials"].refresh_token == "a-refresh-token"


@patch("app.calendar.google_calendar.build")
def test_each_thread_gets_its_own_service(mock_build):
    # googleapiclient's httplib2 connection isn't thread-safe, and parallel
    # calendar reads run in worker threads — sharing one service corrupts the
    # TLS session (RECORD_LAYER_FAILURE), so each thread must build its own.
    mock_build.side_effect = lambda *args, **kwargs: MagicMock()
    client = GoogleCalendarClient(credentials=MagicMock(), calendar_id="primary")
    seen: dict[str, object] = {}

    def capture(name: str) -> None:
        seen[name] = client._service

    first = threading.Thread(target=capture, args=("a",))
    second = threading.Thread(target=capture, args=("b",))
    first.start()
    second.start()
    first.join()
    second.join()

    assert seen["a"] is not seen["b"]
    assert mock_build.call_count == 2
    # One thread keeps a single service rather than rebuilding on every access.
    assert client._service is client._service


def _client_with_mock_service() -> tuple[GoogleCalendarClient, MagicMock]:
    with patch("app.calendar.google_calendar.build") as mock_build:
        service = MagicMock()
        mock_build.return_value = service
        client = GoogleCalendarClient(credentials=MagicMock(), calendar_id="primary")
        # Prime the per-thread service while build() is still mocked, so the
        # rest of each test uses this fake connection.
        assert client._service is service
    return client, service


def test_apply_create_event_includes_recurrence_and_color():
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}

    action = CreateEvent(
        confidence=0.9,
        event=EventDetails(
            title="Standup",
            start=NOW,
            end=LATER,
            recurrence="RRULE:FREQ=WEEKLY;BYDAY=MO,WE",
            color_id="5",
        ),
    )

    result = client.apply(action)

    _, kwargs = service.events().insert.call_args
    body = kwargs["body"]
    assert body["summary"] == "Standup"
    assert body["recurrence"] == ["RRULE:FREQ=WEEKLY;BYDAY=MO,WE"]
    assert body["colorId"] == "5"
    assert result["undo"] == {"type": "delete_event", "event_id": "evt_new"}


def test_apply_create_event_omits_unset_recurrence_and_color():
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}

    action = CreateEvent(confidence=0.9, event=EventDetails(title="Focus time", start=NOW, end=LATER))
    client.apply(action)

    _, kwargs = service.events().insert.call_args
    assert "recurrence" not in kwargs["body"]
    assert "colorId" not in kwargs["body"]


def test_apply_create_event_sets_time_zone_when_the_datetime_carries_a_real_zone():
    # Required by Google for recurring events specifically — it's what
    # recurrence expansion uses to handle DST transitions across
    # occurrences correctly, not just a nicety.
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}

    action = CreateEvent(confidence=0.9, event=EventDetails(title="Shift", start=NOW_ZONED, end=LATER_ZONED))
    client.apply(action)

    _, kwargs = service.events().insert.call_args
    body = kwargs["body"]
    assert body["start"]["timeZone"] == "America/New_York"
    assert body["end"]["timeZone"] == "America/New_York"


def test_apply_create_event_omits_time_zone_for_a_fixed_offset_datetime():
    # Regression guard for the confirm/undo round trip: JSON can only carry
    # a numeric offset, never an IANA name, so after that round trip
    # tzinfo is always a fixed-offset datetime.timezone, not a ZoneInfo.
    # Must omit "timeZone" cleanly here, never crash reading `.key`.
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}

    action = CreateEvent(confidence=0.9, event=EventDetails(title="Shift", start=NOW, end=LATER))
    client.apply(action)

    _, kwargs = service.events().insert.call_args
    body = kwargs["body"]
    assert "timeZone" not in body["start"]
    assert "timeZone" not in body["end"]


def test_apply_create_event_writes_guests_location_and_notes():
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}

    action = CreateEvent(confidence=0.9, event=EventDetails(
        title="Lunch with Sam",
        start=NOW,
        end=LATER,
        attendees=[Attendee(email="sam@example.com")],
        location="Room 2",
        description="Bring the Q4 deck",
    ))

    client.apply(action)

    _, kwargs = service.events().insert.call_args
    body = kwargs["body"]
    assert body["attendees"] == [{"email": "sam@example.com"}]
    assert body["location"] == "Room 2"
    assert body["description"] == "Bring the Q4 deck"


def test_apply_create_event_with_guests_sends_invitations():
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}

    action = CreateEvent(confidence=0.9, event=EventDetails(
        title="Lunch with Sam",
        start=NOW,
        end=LATER,
        attendees=[Attendee(email="sam@example.com")],
    ))

    client.apply(action)

    _, kwargs = service.events().insert.call_args
    # Without this, Google adds the guest silently — nobody is actually invited.
    assert kwargs["sendUpdates"] == "all"


def test_apply_create_event_without_guests_sends_no_invitation():
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}

    action = CreateEvent(confidence=0.9, event=EventDetails(title="Focus time", start=NOW, end=LATER))
    client.apply(action)

    _, kwargs = service.events().insert.call_args
    assert "sendUpdates" not in kwargs


def test_apply_update_event_sets_time_zone_when_the_datetime_carries_a_real_zone():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "start": {"dateTime": NOW.isoformat()}, "end": {"dateTime": LATER.isoformat()},
    }

    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW_ZONED, new_end=LATER_ZONED)
    client.apply(action)

    _, kwargs = service.events().patch.call_args
    body = kwargs["body"]
    assert body["start"] == {"dateTime": NOW_ZONED.isoformat(), "timeZone": "America/New_York"}
    assert body["end"] == {"dateTime": LATER_ZONED.isoformat(), "timeZone": "America/New_York"}


def test_apply_update_event_only_patches_changed_fields():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "start": {"dateTime": NOW.isoformat()},
        "end": {"dateTime": LATER.isoformat()},
        "colorId": "2",
    }

    action = UpdateEvent(confidence=0.9, event_id="evt_1", color_id="7")
    result = client.apply(action)

    _, kwargs = service.events().patch.call_args
    assert kwargs["body"] == {"colorId": "7"}
    assert result["undo"] == {"type": "update_event", "event_id": "evt_1", "calendar_id": "primary", "color_id": "2"}


def test_apply_delete_event_returns_a_restorable_body_for_undo():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "id": "evt_1",
        "etag": "some-etag",
        "summary": "Old meeting",
        "start": {"dateTime": NOW.isoformat()},
        "end": {"dateTime": LATER.isoformat()},
        "colorId": "2",
    }

    action = DeleteEvent(confidence=0.9, event_id="evt_1")
    result = client.apply(action)

    service.events().delete.assert_called_with(calendarId="primary", eventId="evt_1")
    # Only fields worth re-inserting survive — not the old id/etag, which
    # can't be reused on a fresh insert().
    assert result["undo"] == {
        "type": "restore_event",
        "event": {
            "summary": "Old meeting",
            "start": {"dateTime": NOW.isoformat()},
            "end": {"dateTime": LATER.isoformat()},
            "colorId": "2",
        },
        "calendar_id": "primary",
    }


def test_apply_delete_event_restorable_body_handles_all_day_events():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "id": "evt_1",
        "summary": "Holiday",
        "start": {"date": "2026-11-26"},
        "end": {"date": "2026-11-27"},
    }

    action = DeleteEvent(confidence=0.9, event_id="evt_1")
    result = client.apply(action)

    assert result["undo"]["event"]["start"] == {"date": "2026-11-26"}
    assert result["undo"]["event"]["end"] == {"date": "2026-11-27"}


def test_apply_delete_event_with_guests_cancels_with_notification():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "id": "evt_1",
        "summary": "Design review",
        "start": {"dateTime": NOW.isoformat()},
        "end": {"dateTime": LATER.isoformat()},
        "attendees": [{"email": "lee@example.com"}],
    }

    client.apply(DeleteEvent(confidence=0.9, event_id="evt_1"))

    _, kwargs = service.events().delete.call_args
    assert kwargs["sendUpdates"] == "all"


def test_apply_delete_event_without_guests_stays_silent():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "id": "evt_1",
        "summary": "Focus time",
        "start": {"dateTime": NOW.isoformat()},
        "end": {"dateTime": LATER.isoformat()},
    }

    client.apply(DeleteEvent(confidence=0.9, event_id="evt_1"))

    _, kwargs = service.events().delete.call_args
    assert "sendUpdates" not in kwargs


def test_restore_body_keeps_guests_location_and_notes():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "id": "evt_1",
        "summary": "Lunch with Sam",
        "start": {"dateTime": NOW.isoformat()},
        "end": {"dateTime": LATER.isoformat()},
        "attendees": [{"email": "sam@example.com", "displayName": "Sam"}],
        "location": "Room 2",
        "description": "Bring the deck",
    }

    result = client.apply(DeleteEvent(confidence=0.9, event_id="evt_1"))

    restored = result["undo"]["event"]
    assert restored["attendees"] == [{"email": "sam@example.com"}]
    assert restored["location"] == "Room 2"
    assert restored["description"] == "Bring the deck"


def test_undo_delete_event_deletes_the_recreated_event_and_returns_a_redo():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "summary": "Standup",
        "start": {"dateTime": NOW.isoformat()},
        "end": {"dateTime": LATER.isoformat()},
    }

    result = client.undo(UndoDeleteEvent(event_id="evt_new"))

    service.events().delete.assert_called_with(calendarId="primary", eventId="evt_new")
    # Undoing the undo should redo the original create — i.e. restore it.
    assert result["undo"]["type"] == "restore_event"
    assert result["undo"]["event"]["summary"] == "Standup"


def test_undo_update_event_patches_back_the_prior_values_and_returns_a_redo():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "start": {"dateTime": LATER.isoformat()},
        "colorId": "7",
    }

    result = client.undo(UndoUpdateEvent(event_id="evt_1", new_start=NOW, color_id="2"))

    _, kwargs = service.events().patch.call_args
    assert kwargs["eventId"] == "evt_1"
    assert kwargs["body"] == {"start": {"dateTime": NOW.isoformat()}, "colorId": "2"}
    # Undoing the undo should redo the original update — back to what the
    # event looked like right before this undo ran.
    assert result["undo"] == {
        "type": "update_event",
        "event_id": "evt_1",
        "calendar_id": "primary",
        "new_start": LATER.isoformat(),
        "color_id": "7",
    }


def test_undo_restore_event_reinserts_the_event_body_and_returns_a_redo():
    client, service = _client_with_mock_service()
    body = {"summary": "Old meeting", "start": {"dateTime": NOW.isoformat()}, "end": {"dateTime": LATER.isoformat()}}
    service.events().insert().execute.return_value = {"id": "evt_restored"}

    result = client.undo(UndoRestoreEvent(event=body))

    service.events().insert.assert_called_with(calendarId="primary", body=body)
    # Undoing the undo should redo the original delete.
    assert result["undo"] == {"type": "delete_event", "event_id": "evt_restored", "calendar_id": "primary"}


# --- Multi-calendar reads --------------------------------------------------
#
# list_events now reads every readable calendar, not just primary, and tags
# each event with the calendar it came from — the trust fix that keeps "you're
# free at 3" from missing a work meeting on a shared calendar.


def test_list_events_reads_every_readable_calendar_and_tags_each_event():
    client, _ = _client_with_mock_service()
    client.list_calendars = MagicMock(
        return_value=[
            {"id": "primary", "summary": "Personal", "backgroundColor": "#a4bdfc", "accessRole": "owner"},
            {"id": "work@example.com", "summary": "Work", "backgroundColor": "#7ae7bf", "accessRole": "reader"},
            # freeBusyReader can't read full events — must be skipped, not fetched.
            {"id": "holidays", "summary": "Holidays", "accessRole": "freeBusyReader"},
        ]
    )
    client._list_events_for = MagicMock(
        side_effect=lambda cal_id, start, end, time_zone=None: (
            [{"id": "e_work", "start": {"dateTime": NOW.isoformat()}}] if cal_id == "work@example.com"
            else [{"id": "e_primary", "start": {"dateTime": LATER.isoformat()}}]
        )
    )

    events = asyncio.run(client.list_events(NOW, LATER))

    by_id = {e["id"]: e for e in events}
    assert set(by_id) == {"e_primary", "e_work"}
    assert by_id["e_primary"]["calendarId"] == "primary"
    assert by_id["e_primary"]["calendarSummary"] == "Personal"
    assert by_id["e_primary"]["calendarColor"] == "#a4bdfc"
    assert by_id["e_work"]["calendarId"] == "work@example.com"
    assert by_id["e_work"]["calendarSummary"] == "Work"
    # Only the two readable calendars were fetched; the freeBusyReader wasn't.
    assert client._list_events_for.call_count == 2


def test_list_events_skips_a_calendar_whose_read_fails():
    client, _ = _client_with_mock_service()
    client.list_calendars = MagicMock(
        return_value=[
            {"id": "primary", "accessRole": "owner"},
            {"id": "broken", "accessRole": "reader"},
        ]
    )
    client._list_events_for = MagicMock(
        side_effect=lambda cal_id, start, end, time_zone=None: (
            [{"id": "e1", "start": {"dateTime": NOW.isoformat()}}]
            if cal_id == "primary"
            else (_ for _ in ()).throw(RuntimeError("permission denied"))
        )
    )

    events = asyncio.run(client.list_events(NOW, LATER))

    # The readable primary still comes through; the broken one is skipped.
    assert [e["id"] for e in events] == ["e1"]
    assert events[0]["calendarId"] == "primary"


def test_list_events_falls_back_to_primary_when_no_calendar_is_readable():
    client, _ = _client_with_mock_service()
    client.list_calendars = MagicMock(return_value=[])
    client._list_events_for = MagicMock(return_value=[{"id": "e1", "start": {"dateTime": NOW.isoformat()}}])

    events = asyncio.run(client.list_events(NOW, LATER))

    assert [e["id"] for e in events] == ["e1"]
    # The fallback reads the client's own primary id, not "nothing".
    assert client._list_events_for.call_args[0][0] == "primary"


# --- Plans -----------------------------------------------------------------


def _plan_blocks() -> list[dict]:
    return [
        {"title": "Gym", "start": NOW.isoformat(), "end": LATER.isoformat()},
        {"title": "Project", "start": LATER.isoformat(), "end": LATER.isoformat()},
    ]


def test_google_error_detail_surfaces_the_api_message():
    exc = HttpError(
        SimpleNamespace(status=403, reason="Forbidden"),
        b'{"error": {"message": "Request had insufficient authentication scopes."}}',
    )
    assert "insufficient authentication scopes" in google_error_detail(exc)


def test_google_error_detail_falls_back_to_the_status_phrase():
    exc = HttpError(SimpleNamespace(status=500, reason="Internal Server Error"), b"")
    assert "Internal Server Error" in google_error_detail(exc)


def test_apply_plan_creates_every_block_and_returns_one_undo():
    client, service = _client_with_mock_service()
    service.events().insert.return_value.execute.side_effect = [{"id": "e1"}, {"id": "e2"}]
    blocks = _plan_blocks()

    result = client.apply_plan(blocks, calendar_id="work@example.com")

    assert service.events().insert.call_count == 2
    first = service.events().insert.call_args_list[0].kwargs
    assert first["calendarId"] == "work@example.com"
    assert first["body"]["summary"] == "Gym"
    assert result["undo"] == {
        "type": "delete_plan",
        "calendar_id": "work@example.com",
        "event_ids": ["e1", "e2"],
        "blocks": blocks,
    }


def test_undo_delete_plan_deletes_every_created_event():
    client, service = _client_with_mock_service()
    blocks = _plan_blocks()

    result = client.undo(
        UndoDeletePlan(calendar_id="work@example.com", event_ids=["e1", "e2"], blocks=blocks)
    )

    assert service.events().delete.call_count == 2
    assert result["undo"] == {"type": "restore_plan", "calendar_id": "work@example.com", "blocks": blocks}


def test_undo_restore_plan_recreates_the_blocks():
    client, service = _client_with_mock_service()
    service.events().insert.return_value.execute.side_effect = [{"id": "e1"}, {"id": "e2"}]
    blocks = _plan_blocks()

    result = client.undo(UndoRestorePlan(calendar_id="primary", blocks=blocks))

    assert service.events().insert.call_count == 2
    assert result["undo"] == {
        "type": "delete_plan", "calendar_id": "primary", "event_ids": ["e1", "e2"], "blocks": blocks,
    }


def test_calendar_list_is_cached_per_user_so_repeated_reads_skip_the_round_trip():
    from app.calendar import google_calendar

    google_calendar._calendar_list_cache.clear()
    client, service = _client_with_mock_service()
    client._cache_key = "user_cache_test"
    service.calendarList().list().execute.return_value = {"items": [{"id": "primary"}]}
    service.calendarList().list().execute.reset_mock()

    assert client.list_calendars() == [{"id": "primary"}]
    assert client.list_calendars() == [{"id": "primary"}]

    assert service.calendarList().list().execute.call_count == 1
    google_calendar._calendar_list_cache.clear()


def test_calendar_list_is_not_cached_without_a_user_key():
    client, service = _client_with_mock_service()
    service.calendarList().list().execute.return_value = {"items": []}
    service.calendarList().list().execute.reset_mock()

    client.list_calendars()
    client.list_calendars()

    assert service.calendarList().list().execute.call_count == 2


# --- time zones on repeating events and on reads ----------------------------

_WEEKLY = "RRULE:FREQ=WEEKLY;BYDAY=TU"


def _recurring_create(start, end) -> CreateEvent:
    return CreateEvent(
        confidence=0.9, event=EventDetails(title="Class", start=start, end=end, recurrence=_WEEKLY)
    )


def test_a_confirmed_repeating_event_is_given_the_calendars_zone_when_it_has_none():
    # Regression: confirming a repeating event failed with "Missing time zone
    # definition for start time", because the confirm round trip leaves only a
    # numeric offset and Google refuses a repeating event without a zone name.
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}
    client.list_calendars = MagicMock(
        return_value=[{"id": "me@example.com", "primary": True, "timeZone": "America/Los_Angeles"}]
    )

    client.apply(_recurring_create(NOW, LATER))

    body = service.events().insert.call_args.kwargs["body"]
    assert body["start"]["timeZone"] == "America/Los_Angeles"
    assert body["end"]["timeZone"] == "America/Los_Angeles"
    assert body["recurrence"] == [_WEEKLY]


def test_a_repeating_event_with_a_real_zone_keeps_it_and_never_asks_the_calendar():
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}
    client.list_calendars = MagicMock(return_value=[{"id": "x", "primary": True, "timeZone": "UTC"}])

    client.apply(_recurring_create(NOW_ZONED, LATER_ZONED))

    body = service.events().insert.call_args.kwargs["body"]
    assert body["start"]["timeZone"] == "America/New_York"
    client.list_calendars.assert_not_called()


def test_a_one_off_event_never_needs_the_calendar_zone():
    client, service = _client_with_mock_service()
    service.events().insert().execute.return_value = {"id": "evt_new"}
    client.list_calendars = MagicMock()

    client.apply(CreateEvent(confidence=0.9, event=EventDetails(title="Shift", start=NOW, end=LATER)))

    client.list_calendars.assert_not_called()


def test_a_deleted_repeating_event_is_restored_with_its_zone():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "id": "evt_1",
        "summary": "Class",
        "start": {"dateTime": NOW.isoformat(), "timeZone": "America/Los_Angeles"},
        "end": {"dateTime": LATER.isoformat(), "timeZone": "America/Los_Angeles"},
        "recurrence": [_WEEKLY],
    }

    result = client.apply(DeleteEvent(confidence=0.9, event_id="evt_1"))

    restored = result["undo"]["event"]
    assert restored["start"] == {"dateTime": NOW.isoformat(), "timeZone": "America/Los_Angeles"}
    assert restored["end"]["timeZone"] == "America/Los_Angeles"


def test_events_are_read_in_the_users_zone_when_one_is_given():
    # Regression: a calendar set to UTC reported a 4 PM class as 12:00 AM.
    client, service = _client_with_mock_service()
    service.events().list().execute.return_value = {"items": []}

    client._list_events_for("primary", NOW, LATER, "America/Los_Angeles")

    assert service.events().list.call_args.kwargs["timeZone"] == "America/Los_Angeles"


def test_events_are_read_in_the_calendars_own_zone_when_no_zone_is_given():
    client, service = _client_with_mock_service()
    service.events().list().execute.return_value = {"items": []}

    client._list_events_for("primary", NOW, LATER)

    assert "timeZone" not in service.events().list.call_args.kwargs


# --- renaming ----------------------------------------------------------------


def test_apply_update_event_renames_without_touching_the_time():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "summary": "Gym: Push Pull Leg Split",
        "start": {"dateTime": NOW.isoformat()},
        "end": {"dateTime": LATER.isoformat()},
    }

    result = client.apply(UpdateEvent(confidence=0.9, event_id="evt_1", new_title="Push Day"))

    assert service.events().patch.call_args.kwargs["body"] == {"summary": "Push Day"}
    assert result["undo"] == {
        "type": "update_event", "event_id": "evt_1", "calendar_id": "primary", "new_title": "Gym: Push Pull Leg Split",
    }


def test_undoing_a_rename_puts_the_old_title_back_and_can_be_redone():
    client, service = _client_with_mock_service()
    service.events().get().execute.return_value = {
        "summary": "Push Day",
        "start": {"dateTime": NOW.isoformat()},
    }

    result = client.undo(UndoUpdateEvent(event_id="evt_1", new_title="Gym: Push Pull Leg Split"))

    assert service.events().patch.call_args.kwargs["body"] == {"summary": "Gym: Push Pull Leg Split"}
    assert result["undo"]["new_title"] == "Push Day"


def test_a_rename_on_a_series_patches_the_series_master():
    # The validator points a series-scoped action at the master id; the write
    # is then an ordinary patch of that event, which renames every occurrence.
    from app.validator import ActionValidator

    action = UpdateEvent(confidence=0.9, event_id="occurrence_1", scope="series", new_title="Daily Standup")
    events = [{"id": "occurrence_1", "recurringEventId": "master_1", "calendarId": "primary"}]

    result = ActionValidator().validate(action, {"occurrence_1", "master_1"}, events)

    assert result.action.event_id == "master_1"
    assert result.action.new_title == "Daily Standup"
