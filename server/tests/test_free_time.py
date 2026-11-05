from datetime import datetime, timezone

from app.calendar.free_time import find_candidate_slots

NOON = datetime(2026, 11, 5, 12, 0, tzinfo=timezone.utc)
SIX_PM = datetime(2026, 11, 5, 18, 0, tzinfo=timezone.utc)


def _event(start: str, end: str) -> dict:
    return {"start": {"dateTime": start}, "end": {"dateTime": end}}


def test_finds_the_whole_window_when_nothing_is_busy():
    slots = find_candidate_slots(NOON, SIX_PM, 60, [])
    assert slots == [{"start": NOON, "end": NOON.replace(hour=13)}]


def test_finds_the_gap_between_two_meetings():
    events = [
        _event("2026-11-05T12:00:00+00:00", "2026-11-05T13:00:00+00:00"),
        _event("2026-11-05T14:00:00+00:00", "2026-11-05T18:00:00+00:00"),
    ]
    slots = find_candidate_slots(NOON, SIX_PM, 60, events)
    assert slots == [{"start": NOON.replace(hour=13), "end": NOON.replace(hour=14)}]


def test_returns_nothing_when_the_window_is_fully_booked():
    events = [_event("2026-11-05T12:00:00+00:00", "2026-11-05T18:00:00+00:00")]
    assert find_candidate_slots(NOON, SIX_PM, 30, events) == []


def test_ignores_events_outside_the_search_window():
    events = [_event("2026-11-05T08:00:00+00:00", "2026-11-05T09:00:00+00:00")]
    slots = find_candidate_slots(NOON, SIX_PM, 60, events)
    assert slots == [{"start": NOON, "end": NOON.replace(hour=13)}]


def test_all_day_events_never_count_as_busy():
    events = [{"start": {"date": "2026-11-05"}, "end": {"date": "2026-11-06"}}]
    slots = find_candidate_slots(NOON, SIX_PM, 60, events)
    assert slots == [{"start": NOON, "end": NOON.replace(hour=13)}]


def test_caps_the_number_of_returned_slots():
    # Five 1-hour meetings an hour apart, 6 am to 6 pm -> five short gaps.
    events = [
        _event(f"2026-11-05T{hour:02d}:00:00+00:00", f"2026-11-05T{hour:02d}:30:00+00:00")
        for hour in range(6, 18, 2)
    ]
    start = datetime(2026, 11, 5, 6, 0, tzinfo=timezone.utc)
    slots = find_candidate_slots(start, SIX_PM, 15, events)
    assert len(slots) == 3


def test_invalid_window_or_duration_returns_nothing():
    assert find_candidate_slots(SIX_PM, NOON, 30, []) == []
    assert find_candidate_slots(NOON, SIX_PM, 0, []) == []
    assert find_candidate_slots(NOON, SIX_PM, -15, []) == []
