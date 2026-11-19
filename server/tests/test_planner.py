"""The planner is the deterministic bone of "plans you can see before they
happen" — if it proposes a block that collides with a real meeting, the whole
feature is a lie. These pin the placement rules: real free time only, inside
the requested time of day, spread across days, and out of kept-free windows.
"""

from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

from app.calendar.planner import BlockGoal, plan_week

PT = ZoneInfo("America/Los_Angeles")
NOW = datetime(2026, 11, 16, 9, 0, tzinfo=PT)  # Monday morning
MON, TUE, WED, THU, FRI, SAT, SUN = range(7)


def _day(offset: int) -> datetime:
    return NOW.replace(hour=0, minute=0, second=0, microsecond=0) + timedelta(days=offset)


def _at(offset: int, hour: int, minute: int = 0) -> datetime:
    return _day(offset) + timedelta(hours=hour, minutes=minute)


def _event(event_id: str, title: str, start: datetime, end: datetime) -> dict:
    return {
        "id": event_id,
        "summary": title,
        "start": {"dateTime": start.isoformat()},
        "end": {"dateTime": end.isoformat()},
    }


WEEK_START = _day(MON)
WEEK_END = _day(SUN + 1)  # following Monday, midnight


def test_places_each_goal_the_requested_number_of_times():
    blocks = plan_week(
        WEEK_START,
        WEEK_END,
        [
            BlockGoal("Gym", count=3, duration_minutes=60),
            BlockGoal("Project", count=2, duration_minutes=180, time_of_day="afternoon"),
        ],
        events=[],
        now=NOW,
    )

    assert sum(1 for block in blocks if block.title == "Gym") == 3
    assert sum(1 for block in blocks if block.title == "Project") == 2


def test_blocks_never_overlap_an_existing_event():
    events = [_event("standup", "Standup", _at(MON, 9, 30), _at(MON, 10))]

    blocks = plan_week(
        WEEK_START, WEEK_END,
        [BlockGoal("Gym", count=1, duration_minutes=60)],
        events=events, now=NOW,
    )

    # Now is 9:00, the standup eats 9:30-10:00, so the first clean hour is 10-11.
    assert (blocks[0].start, blocks[0].end) == (_at(MON, 10), _at(MON, 11))


def test_an_event_already_running_pushes_the_slot_after_it():
    events = [_event("long", "Long meeting", _at(MON, 7), _at(MON, 9, 30))]

    blocks = plan_week(
        WEEK_START, WEEK_END,
        [BlockGoal("Gym", count=1, duration_minutes=60, time_of_day="morning")],
        events=events, now=NOW,
    )

    assert (blocks[0].start, blocks[0].end) == (_at(MON, 9, 30), _at(MON, 10, 30))


def test_blocks_stay_inside_the_requested_time_of_day():
    blocks = plan_week(
        WEEK_START, WEEK_END,
        [BlockGoal("Project", count=2, duration_minutes=120, time_of_day="afternoon")],
        events=[], now=NOW,
    )

    assert len(blocks) == 2
    for block in blocks:
        midnight = block.start.replace(hour=0, minute=0, second=0, microsecond=0)
        assert block.start >= midnight + timedelta(hours=12)
        assert block.end <= midnight + timedelta(hours=17)


def test_keep_free_windows_are_respected():
    goal = BlockGoal("Wind down", count=1, duration_minutes=120, time_of_day="evening", preferred_days=("FR",))
    friday_evening = (_at(FRI, 17), _at(FRI, 21))

    without = plan_week(WEEK_START, WEEK_END, [goal], events=[], now=NOW)
    assert without and without[0].start == _at(FRI, 17)

    with_keep = plan_week(WEEK_START, WEEK_END, [goal], events=[], now=NOW, keep_free=[friday_evening])
    assert with_keep == []


def test_never_plans_in_the_past():
    blocks = plan_week(
        WEEK_START, WEEK_END,
        [BlockGoal("Gym", count=1, duration_minutes=60)],
        events=[], now=NOW,
    )

    assert blocks[0].start >= NOW


def test_blocks_land_on_preferred_days():
    blocks = plan_week(
        WEEK_START, WEEK_END,
        [BlockGoal("Gym", count=2, duration_minutes=60, preferred_days=("TU", "TH"))],
        events=[], now=NOW,
    )

    assert [block.start.weekday() for block in blocks] == [TUE, THU]


def test_occurrences_spread_across_days():
    blocks = plan_week(
        WEEK_START, WEEK_END,
        [BlockGoal("Gym", count=3, duration_minutes=60)],
        events=[], now=NOW,
    )

    assert len({block.start.date() for block in blocks}) == 3


def test_a_goal_that_cannot_fit_places_what_it_can():
    # Every weekday afternoon is one long meeting.
    events = [_event(f"m{day}", "Meeting", _at(day, 12), _at(day, 17)) for day in range(MON, FRI + 1)]

    blocks = plan_week(
        WEEK_START, WEEK_END,
        [BlockGoal(
            "Project", count=2, duration_minutes=180, time_of_day="afternoon",
            preferred_days=("MO", "TU", "WE", "TH", "FR"),
        )],
        events=events, now=NOW,
    )

    assert blocks == []


def test_plans_the_example_week():
    events = [
        _event("standup_mon", "Standup", _at(MON, 9, 30), _at(MON, 10)),
        _event("standup_wed", "Standup", _at(WED, 9, 30), _at(WED, 10)),
        _event("1on1", "1:1 with Sam", _at(MON, 15), _at(MON, 16)),
        _event("design", "Design review", _at(TUE, 10), _at(TUE, 11)),
    ]

    blocks = plan_week(
        WEEK_START, WEEK_END,
        [
            BlockGoal("Gym", count=3, duration_minutes=60),
            BlockGoal("Project", count=2, duration_minutes=180, time_of_day="afternoon"),
        ],
        events=events,
        now=NOW,
        keep_free=[(_at(FRI, 17), _at(FRI, 21))],
    )

    assert sum(1 for block in blocks if block.title == "Gym") == 3
    assert sum(1 for block in blocks if block.title == "Project") == 2

    busy = [
        (_at(MON, 9, 30), _at(MON, 10)),
        (_at(WED, 9, 30), _at(WED, 10)),
        (_at(MON, 15), _at(MON, 16)),
        (_at(TUE, 10), _at(TUE, 11)),
        (_at(FRI, 17), _at(FRI, 21)),
    ]
    for block in blocks:
        assert all(not (block.start < end and start < block.end) for start, end in busy)
