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

    # Now is 9:00 and the standup eats 9:30-10:00. The gym aims for mid-morning
    # but keeps a buffer from the standup, so the first clean quarter hour is
    # 10:15 — not 10:00, flush against the meeting.
    assert (blocks[0].start, blocks[0].end) == (_at(MON, 10, 15), _at(MON, 11, 15))


def test_an_event_already_running_pushes_the_slot_after_it():
    events = [_event("long", "Long meeting", _at(MON, 7), _at(MON, 9, 30))]

    blocks = plan_week(
        WEEK_START, WEEK_END,
        [BlockGoal("Gym", count=1, duration_minutes=60, time_of_day="morning")],
        events=events, now=NOW,
    )

    # The meeting ends at 9:30; a buffer and the quarter-hour grid make it 9:45.
    assert (blocks[0].start, blocks[0].end) == (_at(MON, 9, 45), _at(MON, 10, 45))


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
    # Evening goals aim for after dinner, so a two-hour block sits at the end of
    # the evening range rather than at its very start.
    assert without and _at(FRI, 17) <= without[0].start <= _at(FRI, 19)
    assert without[0].end <= _at(FRI, 21)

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


# --- A day that looks arranged, not queued -----------------------------------

DAY = (_day(TUE), _day(WED))


def _plan_one_day(goals, events=None):
    return plan_week(DAY[0], DAY[1], goals, events=events or [], now=NOW)


def test_open_ended_activities_spread_across_the_day():
    blocks = _plan_one_day([
        BlockGoal("Gym", duration_minutes=60),
        BlockGoal("Read", duration_minutes=30),
        BlockGoal("Guitar", duration_minutes=30),
    ])

    by_title = {block.title: block for block in blocks}
    assert set(by_title) == {"Gym", "Read", "Guitar"}
    assert by_title["Gym"].start < _at(TUE, 12)
    assert _at(TUE, 12) <= by_title["Read"].start < _at(TUE, 17)
    assert by_title["Guitar"].start >= _at(TUE, 17)


def test_blocks_keep_a_buffer_from_meetings_and_from_each_other():
    events = [_event("sync", "Sync", _at(TUE, 9, 30), _at(TUE, 10))]
    blocks = _plan_one_day(
        [BlockGoal("Gym", duration_minutes=60), BlockGoal("Read", duration_minutes=30)], events
    )

    spans = sorted([(b.start, b.end) for b in blocks] + [(_at(TUE, 9, 30), _at(TUE, 10))])
    for (_, earlier_end), (later_start, _) in zip(spans, spans[1:]):
        assert later_start - earlier_end >= timedelta(minutes=10)


def test_a_block_steers_clear_of_lunch_when_there_is_room():
    events = [_event("morning", "Workshop", _at(TUE, 8), _at(TUE, 11, 45))]
    blocks = _plan_one_day([BlockGoal("Gym", duration_minutes=60)], events)

    assert len(blocks) == 1
    assert not (blocks[0].start < _at(TUE, 13) and _at(TUE, 12) < blocks[0].end)


def test_a_tight_day_falls_back_to_flush_placement_rather_than_dropping_the_block():
    # The only hour left before noon is exactly 9-10, between two meetings, so
    # there is no room for a buffer on either side.
    events = [
        _event("early", "Early", _at(TUE, 8), _at(TUE, 9)),
        _event("block", "Block", _at(TUE, 10), _at(TUE, 12)),
    ]
    blocks = _plan_one_day([BlockGoal("Gym", duration_minutes=60, time_of_day="morning")], events)

    assert [(b.start, b.end) for b in blocks] == [(_at(TUE, 9), _at(TUE, 10))]


def test_a_repeating_goal_keeps_the_same_time_each_day():
    blocks = plan_week(
        WEEK_START, WEEK_END, [BlockGoal("Gym", count=3, duration_minutes=60)], events=[], now=NOW
    )

    assert len(blocks) == 3
    assert len({(block.start.hour, block.start.minute) for block in blocks}) == 1


def test_blocks_start_on_the_quarter_hour():
    blocks = _plan_one_day([BlockGoal("Gym", duration_minutes=45), BlockGoal("Read", duration_minutes=20)])

    assert all(block.start.minute % 15 == 0 for block in blocks)


# --- Saying what did not fit ---------------------------------------------------

from app.calendar.planner import UnplacedGoal, plan_goals  # noqa: E402


def test_a_goal_that_fits_everywhere_reports_nothing_unplaced():
    result = plan_goals(DAY[0], DAY[1], [BlockGoal("Gym", duration_minutes=60)], events=[], now=NOW)

    assert len(result.blocks) == 1
    assert result.unplaced == []


def test_a_goal_that_cannot_fit_is_reported_with_how_far_it_got():
    # A packed day: the only openings are far shorter than the 3 hours asked for.
    events = [_event("all-day-work", "Work", _at(TUE, 8), _at(TUE, 21))]
    result = plan_goals(DAY[0], DAY[1], [BlockGoal("Project", duration_minutes=180)], events=events, now=NOW)

    assert result.blocks == []
    assert result.unplaced == [UnplacedGoal("Project", 1, 0, 180, "any")]


def test_a_partly_placed_goal_says_how_many_landed():
    # Two weekdays blocked, three free: asking for 4 places 3.
    events = [_event(f"m{day}", "Meeting", _at(day, 8), _at(day, 21)) for day in (MON, TUE)]
    result = plan_goals(
        WEEK_START, WEEK_END,
        [BlockGoal("Gym", count=6, duration_minutes=60, preferred_days=("MO", "TU", "WE", "TH", "FR"))],
        events=events, now=NOW,
    )

    assert len(result.blocks) == 3
    assert result.unplaced == [UnplacedGoal("Gym", 6, 3, 60, "any")]
    assert result.unplaced[0].missing == 3


def test_only_the_goal_that_did_not_fit_is_reported():
    events = [_event("evening", "Dinner out", _at(TUE, 17), _at(TUE, 21))]
    result = plan_goals(
        DAY[0], DAY[1],
        [
            BlockGoal("Gym", duration_minutes=60, time_of_day="morning"),
            BlockGoal("Guitar", duration_minutes=30, time_of_day="evening"),
        ],
        events=events, now=NOW,
    )

    assert [block.title for block in result.blocks] == ["Gym"]
    assert [goal.title for goal in result.unplaced] == ["Guitar"]


def test_a_week_already_under_way_is_planned_in_the_users_own_days():
    # Regression: with "now" in UTC (as the server has it) and a window that
    # began earlier this week, days were built in UTC, so "afternoon" blocks
    # for a Pacific user landed at 6 AM.
    from datetime import timezone
    from zoneinfo import ZoneInfo

    pacific = ZoneInfo("America/Los_Angeles")
    monday = datetime(2026, 11, 16, tzinfo=pacific)
    now_utc = datetime(2026, 11, 16, 17, 0, tzinfo=timezone.utc)  # 9 AM Pacific

    result = plan_goals(monday, monday + timedelta(days=7), [BlockGoal("Study", 3, 120, "afternoon")],
                        events=[], now=now_utc)

    assert [b.start.astimezone(pacific).hour for b in result.blocks] == [14, 14, 14]
