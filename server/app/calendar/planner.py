"""Turns a goal ("gym three times, two afternoons on the project, Friday
evening free") into a real, conflict-free week of blocks.

This is the deterministic half of "plans you can see before they happen": the
intent model decides *what* the user wants and roughly when, this decides
*when there is actually room* without colliding with what's already on the
calendar. Nothing here is booked — it only proposes blocks for the user to
review, adjust, and accept.

Same trust rules as `free_time.py`: slots are computed from the real calendar,
never guessed, so a proposal is always something the calendar can actually
hold. Existing events are read through the same `event_interval` used by
conflict detection, so all-day entries are ignored exactly as they are there.
"""

from dataclasses import dataclass
from datetime import datetime, timedelta

from app.calendar.conflicts import event_interval

#: Planning keeps to waking, workable hours, same spirit as free_time.py's
#: REASONABLE_START_HOUR/REASONABLE_END_HOUR — a free 3am is not a useful
#: block to propose.
DAY_START_HOUR = 8
DAY_END_HOUR = 21

_TIME_OF_DAY_HOURS = {
    "morning": (8, 12),
    "afternoon": (12, 17),
    "evening": (17, 21),
    "any": (8, 21),
}

_WEEKDAY = {"MO": 0, "TU": 1, "WE": 2, "TH": 3, "FR": 4, "SA": 5, "SU": 6}


@dataclass(frozen=True)
class BlockGoal:
    """One kind of thing the user wants in their week, and roughly when."""

    title: str
    count: int = 1
    duration_minutes: int = 60
    time_of_day: str = "any"
    #: Optional day restrictions, RRULE style ("MO", "WE", ...). None = any day.
    preferred_days: tuple[str, ...] | None = None


@dataclass(frozen=True)
class PlannedBlock:
    title: str
    start: datetime
    end: datetime


def plan_week(
    window_start: datetime,
    window_end: datetime,
    goals: list[BlockGoal],
    *,
    events: list[dict],
    now: datetime,
    keep_free: list[tuple[datetime, datetime]] | None = None,
) -> list[PlannedBlock]:
    """Place every goal's occurrences into real free time across the window.

    Each occurrence goes on its own day when possible — "gym three times"
    becomes three separate days, not three blocks stacked on Monday — and
    only inside the goal's time-of-day range. A goal that can't fit all its
    occurrences places as many as it can; the caller compares against the
    request to say so.

    Returns the proposed blocks sorted by start time.
    """
    busy = _busy_intervals(events, keep_free or ())
    placed: list[tuple[datetime, datetime]] = []
    proposed: list[PlannedBlock] = []

    for goal in goals:
        duration = timedelta(minutes=goal.duration_minutes)
        remaining = goal.count
        for day in _candidate_days(window_start, window_end, now, goal.preferred_days):
            if remaining <= 0:
                break
            range_start, range_end = _time_range(
                day, goal.time_of_day, window_start, window_end, now
            )
            slot = _earliest_slot(range_start, range_end, sorted(busy + placed), duration)
            if slot is None:
                continue
            placed.append(slot)
            proposed.append(PlannedBlock(title=goal.title, start=slot[0], end=slot[1]))
            remaining -= 1

    proposed.sort(key=lambda block: block.start)
    return proposed


def _candidate_days(
    window_start: datetime,
    window_end: datetime,
    now: datetime,
    preferred_days: tuple[str, ...] | None,
) -> list[datetime]:
    """One midnight-anchored datetime per eligible day in the window."""
    day = max(window_start, now).replace(hour=0, minute=0, second=0, microsecond=0)
    allowed = None
    if preferred_days:
        allowed = {_WEEKDAY[name.upper()] for name in preferred_days if name.upper() in _WEEKDAY}
    days: list[datetime] = []
    while day < window_end:
        if allowed is None or day.weekday() in allowed:
            days.append(day)
        day += timedelta(days=1)
    return days


def _time_range(
    day: datetime,
    time_of_day: str,
    window_start: datetime,
    window_end: datetime,
    now: datetime,
) -> tuple[datetime, datetime]:
    start_hour, end_hour = _TIME_OF_DAY_HOURS.get(time_of_day, _TIME_OF_DAY_HOURS["any"])
    return (
        max(day + timedelta(hours=start_hour), window_start, now),
        min(day + timedelta(hours=end_hour), window_end),
    )


def _busy_intervals(
    events: list[dict], keep_free: list[tuple[datetime, datetime]]
) -> list[tuple[datetime, datetime]]:
    intervals: list[tuple[datetime, datetime]] = []
    for event in events:
        interval = event_interval(event)
        if interval:
            intervals.append(interval)
    intervals.extend(keep_free)
    return sorted(intervals)


def _earliest_slot(
    range_start: datetime,
    range_end: datetime,
    busy: list[tuple[datetime, datetime]],
    duration: timedelta,
) -> tuple[datetime, datetime] | None:
    """The first stretch of at least `duration` inside the range with nothing
    already on it. `busy` must be sorted."""
    if range_end - range_start < duration:
        return None
    cursor = range_start
    for start, end in busy:
        if end <= cursor:
            continue
        if start >= range_end:
            break
        if start - cursor >= duration:
            return (cursor, cursor + duration)
        cursor = max(cursor, end)
        if cursor >= range_end:
            return None
    if range_end - cursor >= duration:
        return (cursor, cursor + duration)
    return None
