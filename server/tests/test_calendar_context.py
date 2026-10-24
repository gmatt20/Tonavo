from unittest.mock import MagicMock

from app.calendar.context import fetch_calendar_context


async def test_fetch_calendar_context_builds_context_from_real_events():
    calendar = MagicMock()
    calendar.list_events.return_value = [{"id": "evt_1"}, {"id": "evt_2"}]

    calendar_context, existing_event_ids = await fetch_calendar_context(calendar)

    assert "events" in calendar_context and "now" in calendar_context
    assert existing_event_ids == {"evt_1", "evt_2"}
