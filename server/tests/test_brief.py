"""The morning nudge has to stay rare and concrete: only for a real
back-to-back pair, only when the user actually asked about today. Otherwise
it's exactly the AI-summary filler people tune out.
"""

from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

from app.calendar.brief import morning_fix
from app.schemas.actions import CreateEvent, EventDetails, QuerySchedule

PT = ZoneInfo("America/Los_Angeles")
NOW = datetime(2026, 11, 16, 9, 0, tzinfo=PT)  # Monday


def _event(event_id: str, title: str, start: datetime, end: datetime) -> dict:
    return {
        "id": event_id,
        "summary": title,
        "start": {"dateTime": start.isoformat()},
        "end": {"dateTime": end.isoformat()},
    }


def _today_window() -> list[QuerySchedule]:
    midnight = NOW.replace(hour=0, minute=0, second=0, microsecond=0)
    return [QuerySchedule(confidence=0.9, window_start=midnight, window_end=midnight + timedelta(days=1))]


def _back_to_back_events() -> list[dict]:
    return [
        _event("a", "Standup", NOW.replace(hour=14), NOW.replace(hour=15)),
        _event("b", "Review", NOW.replace(hour=15), NOW.replace(hour=16)),
    ]


def test_back_to_back_events_get_a_buffer_suggestion():
    fix = morning_fix(_today_window(), _back_to_back_events(), "America/Los_Angeles", now=NOW)

    assert fix is not None
    assert "back to back" in fix
    assert "buffer" in fix


def test_a_real_gap_is_not_a_problem():
    events = [
        _event("a", "Standup", NOW.replace(hour=14), NOW.replace(hour=15)),
        _event("b", "Review", NOW.replace(hour=17), NOW.replace(hour=18)),
    ]

    assert morning_fix(_today_window(), events, "America/Los_Angeles", now=NOW) is None


def test_events_on_another_day_are_ignored():
    tomorrow = NOW + timedelta(days=1)
    events = [
        _event("a", "Standup", tomorrow.replace(hour=14), tomorrow.replace(hour=15)),
        _event("b", "Review", tomorrow.replace(hour=15), tomorrow.replace(hour=16)),
    ]

    assert morning_fix(_today_window(), events, "America/Los_Angeles", now=NOW) is None


def test_a_query_about_another_day_gets_no_nudge():
    tomorrow = NOW + timedelta(days=1)
    midnight = tomorrow.replace(hour=0, minute=0, second=0, microsecond=0)
    window = [QuerySchedule(confidence=0.9, window_start=midnight, window_end=midnight + timedelta(days=1))]

    assert morning_fix(window, _back_to_back_events(), "America/Los_Angeles", now=NOW) is None


def test_a_write_command_gets_no_nudge():
    create = CreateEvent(
        confidence=0.9, event=EventDetails(title="Coffee", start=NOW, end=NOW + timedelta(hours=1))
    )

    assert morning_fix([create], _back_to_back_events(), "America/Los_Angeles", now=NOW) is None
