from datetime import datetime, timedelta, timezone
from unittest.mock import AsyncMock

from app.calendar.context import CONTEXT_WINDOW_FUTURE, CONTEXT_WINDOW_PAST, fetch_calendar_context


async def test_fetch_calendar_context_builds_context_from_real_events():
    calendar = AsyncMock()
    calendar.list_events.return_value = [{"id": "evt_1"}, {"id": "evt_2"}]

    calendar_context, existing_event_ids = await fetch_calendar_context(calendar)

    assert "events" in calendar_context and "now" in calendar_context
    assert existing_event_ids == {"evt_1", "evt_2"}


async def test_fetch_calendar_context_defaults_to_the_window_around_now():
    calendar = AsyncMock()
    calendar.list_events.return_value = []

    await fetch_calendar_context(calendar)

    start, end = calendar.list_events.call_args[0]
    now = datetime.now(timezone.utc)
    assert abs(start - (now - CONTEXT_WINDOW_PAST)) < timedelta(seconds=5)
    assert abs(end - (now + CONTEXT_WINDOW_FUTURE)) < timedelta(seconds=5)


async def test_fetch_calendar_context_widens_to_cover_a_displayed_window_outside_the_default():
    calendar = AsyncMock()
    calendar.list_events.return_value = []
    # A month the user navigated to, well outside the default +/- window.
    far_start = datetime.now(timezone.utc) + timedelta(days=60)
    far_end = far_start + timedelta(days=30)

    await fetch_calendar_context(calendar, additional_window=(far_start, far_end))

    start, end = calendar.list_events.call_args[0]
    assert start <= far_start
    assert end >= far_end


async def test_fetch_calendar_context_never_narrows_below_the_default_window():
    calendar = AsyncMock()
    calendar.list_events.return_value = []
    # A displayed window entirely inside the default +/- window shouldn't
    # shrink the fetch — the default is still the floor.
    now = datetime.now(timezone.utc)
    narrow_window = (now, now + timedelta(hours=1))

    await fetch_calendar_context(calendar, additional_window=narrow_window)

    start, end = calendar.list_events.call_args[0]
    assert start <= now - CONTEXT_WINDOW_PAST + timedelta(seconds=5)
    assert end >= now + CONTEXT_WINDOW_FUTURE - timedelta(seconds=5)


async def test_fetch_calendar_context_includes_series_master_ids():
    # A whole-series update/delete targets the master id, which the expanded
    # occurrence list never contains as its own item — so it has to be a
    # valid target here too.
    calendar = AsyncMock()
    calendar.list_events.return_value = [
        {"id": "evt_occ_1", "recurringEventId": "series_1"},
        {"id": "evt_solo"},
    ]

    _, existing_event_ids = await fetch_calendar_context(calendar)

    assert existing_event_ids == {"evt_occ_1", "evt_solo", "series_1"}


async def test_events_are_requested_in_the_users_zone():
    calendar = AsyncMock()
    calendar.list_events.return_value = []

    await fetch_calendar_context(calendar, time_zone="America/Los_Angeles")

    assert calendar.list_events.call_args.kwargs["time_zone"] == "America/Los_Angeles"


async def test_a_made_up_zone_is_dropped_rather_than_sent_to_google():
    calendar = AsyncMock()
    calendar.list_events.return_value = []

    await fetch_calendar_context(calendar, time_zone="Not/A/Zone")

    assert calendar.list_events.call_args.kwargs["time_zone"] is None


async def test_no_zone_means_the_calendars_own():
    calendar = AsyncMock()
    calendar.list_events.return_value = []

    await fetch_calendar_context(calendar)

    assert calendar.list_events.call_args.kwargs["time_zone"] is None
