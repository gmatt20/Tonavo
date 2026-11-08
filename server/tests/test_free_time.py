from datetime import datetime, timedelta, timezone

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


# --- Alternatives offered when something clashes --------------------------

from app.calendar.free_time import find_alternative_slots  # noqa: E402

DAY = datetime(2026, 11, 7, tzinfo=timezone.utc)


def _busy(event_id, start_hour, end_hour):
    return {
        "id": event_id,
        "summary": "Shift",
        "start": {"dateTime": DAY.replace(hour=start_hour).isoformat()},
        "end": {"dateTime": DAY.replace(hour=end_hour).isoformat()},
    }


def test_alternatives_are_offered_around_the_thing_that_clashed():
    # Wanted 7-8pm, but a shift runs 6-10pm: the openings must avoid it.
    slots = find_alternative_slots(
        DAY.replace(hour=19),
        DAY.replace(hour=20),
        [_busy("shift", 18, 22)],
        now=DAY.replace(hour=14),
    )
    assert slots
    for slot in slots:
        assert slot["end"] <= DAY.replace(hour=18) or slot["start"] >= DAY.replace(hour=22)


def test_alternatives_never_land_in_the_past():
    slots = find_alternative_slots(
        DAY.replace(hour=19),
        DAY.replace(hour=20),
        [_busy("shift", 18, 22)],
        now=DAY.replace(hour=14),
    )
    assert all(slot["start"] >= DAY.replace(hour=14) for slot in slots)


def test_the_event_being_moved_does_not_block_its_own_alternatives():
    # Without ignoring itself, a 2-3pm event occupies the only gap it
    # could move into and we would offer nothing.
    events = [_busy("moving", 14, 15), _busy("shift", 15, 23)]
    slots = find_alternative_slots(
        DAY.replace(hour=16),
        DAY.replace(hour=17),
        events,
        now=DAY.replace(hour=13),
        ignoring_event_id="moving",
    )
    assert slots


def test_no_alternatives_when_the_rest_of_the_day_is_full():
    booked_solid = {
        "id": "all",
        "summary": "Shift",
        "start": {"dateTime": DAY.replace(hour=13).isoformat()},
        "end": {"dateTime": (DAY + timedelta(days=1)).isoformat()},
    }
    slots = find_alternative_slots(
        DAY.replace(hour=19), DAY.replace(hour=20), [booked_solid], now=DAY.replace(hour=13)
    )
    assert slots == []


def test_alternatives_are_never_in_the_middle_of_the_night():
    # Reported: an 8pm request clashing with a 6-10pm shift came back
    # offering 12-1 AM, which is free but not an alternative anyone wants.
    slots = find_alternative_slots(
        DAY.replace(hour=20),
        DAY.replace(hour=21),
        [_busy("shift", 18, 22)],
        now=DAY.replace(hour=1),
    )
    assert slots
    for slot in slots:
        assert 7 <= slot["start"].hour
        assert slot["end"].hour <= 23 or slot["end"].hour == 0


def test_alternatives_land_next_to_the_requested_time_not_the_start_of_the_day():
    # The free stretch runs 7am-6pm, but against an 8pm request the useful
    # offer out of it is 5pm, not 7am.
    slots = find_alternative_slots(
        DAY.replace(hour=20),
        DAY.replace(hour=21),
        [_busy("shift", 18, 22)],
        now=DAY.replace(hour=1),
    )
    starts = {slot["start"] for slot in slots}
    assert DAY.replace(hour=22) in starts, "the hour right after the shift"
    assert DAY.replace(hour=17) in starts, "the hour right before the shift"
    assert DAY.replace(hour=7) not in starts


def test_the_closest_alternative_is_offered_first():
    slots = find_alternative_slots(
        DAY.replace(hour=20),
        DAY.replace(hour=21),
        [_busy("shift", 18, 22)],
        now=DAY.replace(hour=1),
    )
    assert slots[0]["start"] == DAY.replace(hour=22)
