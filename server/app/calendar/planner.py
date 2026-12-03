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

Placement aims for a day that looks like a person arranged it, not a packed
queue: each goal aims for a sensible time (its time of day, or spread across
the day when it has none), keeps a short buffer from meetings and other
blocks, steers clear of lunch and dinner, and uses the same time on each day
it repeats. Only when a day is too tight for that does it fall back to
squeezing a block in flush against its neighbours.
"""

import math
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

#: Breathing room kept between a block and whatever is next to it.
BUFFER_MINUTES = 10
#: Blocks start on quarter hours, the way people schedule.
_GRID_MINUTES = 15

#: Minutes from midnight. Meals are avoided, not forbidden: a day with no other
#: room still gets its block, over lunch if it has to be.
_MEALS = ((12 * 60, 13 * 60), (18 * 60 + 30, 19 * 60 + 30))
_MEAL_PENALTY = 240

#: Where a goal aims, by time of day. A goal with no time of day is spread
#: across the day instead (see `_anchors`).
_ANCHOR_MINUTES = {"morning": 9 * 60, "afternoon": 14 * 60, "evening": 19 * 60 + 30}
_SPREAD_FIRST = 9 * 60
_SPREAD_LAST = 19 * 60 + 30
_SPREAD_ALONE = 10 * 60


@dataclass(frozen=True)
class BlockGoal:
    """One kind of thing the user wants in their week, and roughly when."""

    title: str
    count: int = 1
    duration_minutes: int = 60
    time_of_day: str = "any"
    #: Optional day restrictions, RRULE style ("MO", "WE", ...). None = any day.
    preferred_days: tuple[str, ...] | None = None
    #: An explicit window in hours ("between 12 and 6" is 12.0, 18.0), which
    #: wins over time_of_day's buckets when given.
    earliest: float | None = None
    latest: float | None = None


@dataclass(frozen=True)
class PlannedBlock:
    title: str
    start: datetime
    end: datetime


@dataclass(frozen=True)
class UnplacedGoal:
    """A goal the planner could not fully place, and how far it got."""

    title: str
    requested: int
    placed: int
    duration_minutes: int
    time_of_day: str

    @property
    def missing(self) -> int:
        return self.requested - self.placed


@dataclass(frozen=True)
class PlanResult:
    blocks: list[PlannedBlock]
    #: Goals that did not fully fit, in the order they were asked for.
    unplaced: list[UnplacedGoal]


def plan_week(
    window_start: datetime,
    window_end: datetime,
    goals: list[BlockGoal],
    *,
    events: list[dict],
    now: datetime,
    keep_free: list[tuple[datetime, datetime]] | None = None,
    buffer_minutes: int = BUFFER_MINUTES,
) -> list[PlannedBlock]:
    """The proposed blocks alone — see `plan_goals` for what did not fit."""
    return plan_goals(
        window_start, window_end, goals, events=events, now=now, keep_free=keep_free, buffer_minutes=buffer_minutes
    ).blocks


def plan_goals(
    window_start: datetime,
    window_end: datetime,
    goals: list[BlockGoal],
    *,
    events: list[dict],
    now: datetime,
    keep_free: list[tuple[datetime, datetime]] | None = None,
    buffer_minutes: int = BUFFER_MINUTES,
) -> PlanResult:
    """Place every goal's occurrences into real free time across the window.

    Each occurrence goes on its own day when possible — "gym three times"
    becomes three separate days, not three blocks stacked on Monday — and
    only inside the goal's time-of-day range. A goal that can't fit all its
    occurrences places as many as it can, and is reported as unplaced so the
    reply can say what was left out instead of implying everything landed.

    Returns the proposed blocks sorted by start time, and the goals that did
    not fully fit.
    """
    busy = _busy_intervals(events, keep_free or ())
    placed: list[tuple[datetime, datetime]] = []
    proposed: list[PlannedBlock] = []
    unplaced: list[UnplacedGoal] = []
    buffer = timedelta(minutes=buffer_minutes)

    for goal, anchor_minutes in zip(goals, _anchors(goals)):
        duration = timedelta(minutes=goal.duration_minutes)
        remaining = goal.count
        for day in _candidate_days(window_start, window_end, now, goal.preferred_days):
            if remaining <= 0:
                break
            range_start, range_end = _time_range(
                day, goal.time_of_day, window_start, window_end, now, goal.earliest, goal.latest
            )
            slot = _best_slot(day, range_start, range_end, sorted(busy + placed), duration, anchor_minutes, buffer)
            if slot is None:
                continue
            placed.append(slot)
            proposed.append(PlannedBlock(title=goal.title, start=slot[0], end=slot[1]))
            remaining -= 1
        if remaining > 0:
            unplaced.append(
                UnplacedGoal(
                    title=goal.title,
                    requested=goal.count,
                    placed=goal.count - remaining,
                    duration_minutes=goal.duration_minutes,
                    time_of_day=goal.time_of_day,
                )
            )

    proposed.sort(key=lambda block: block.start)
    return PlanResult(blocks=proposed, unplaced=unplaced)


def _candidate_days(
    window_start: datetime,
    window_end: datetime,
    now: datetime,
    preferred_days: tuple[str, ...] | None,
) -> list[datetime]:
    """One midnight-anchored datetime per eligible day in the window."""
    # Days are the user's days: read "now" in the window's own zone, or a UTC
    # "now" turns every day into a UTC day and "afternoon" lands at dawn.
    day = max(window_start, now.astimezone(window_start.tzinfo)).replace(hour=0, minute=0, second=0, microsecond=0)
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
    earliest: float | None = None,
    latest: float | None = None,
) -> tuple[datetime, datetime]:
    start_hour, end_hour = _TIME_OF_DAY_HOURS.get(time_of_day, _TIME_OF_DAY_HOURS["any"])
    start_hour = earliest if earliest is not None else start_hour
    end_hour = latest if latest is not None else end_hour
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


def _anchors(goals: list[BlockGoal]) -> list[int]:
    """Minutes from midnight each goal aims for. Goals with a time of day aim
    for a sensible point inside it; goals without one are spread evenly across
    the day, so three open-ended activities land morning, afternoon and
    evening instead of stacking up at the first free hour."""
    open_ended = [i for i, goal in enumerate(goals) if goal.time_of_day not in _ANCHOR_MINUTES]
    anchors: list[int] = []
    for i, goal in enumerate(goals):
        if goal.earliest is not None:
            # An explicit window: aim for its start, so blocks sit early in it.
            anchors.append(round(goal.earliest * 60))
        elif goal.time_of_day in _ANCHOR_MINUTES:
            anchors.append(_ANCHOR_MINUTES[goal.time_of_day])
        elif len(open_ended) == 1:
            anchors.append(_SPREAD_ALONE)
        else:
            position = open_ended.index(i)
            anchors.append(_SPREAD_FIRST + round(position * (_SPREAD_LAST - _SPREAD_FIRST) / (len(open_ended) - 1)))
    return anchors


def _best_slot(
    day: datetime,
    range_start: datetime,
    range_end: datetime,
    busy: list[tuple[datetime, datetime]],
    duration: timedelta,
    anchor_minutes: int,
    buffer: timedelta,
) -> tuple[datetime, datetime] | None:
    """The slot in the range closest to where the goal aims, off meals and
    clear of its neighbours by a buffer. If the day is too tight for a buffer,
    the same search without one."""
    for padding in (buffer, timedelta(0)):
        slot = _scored_slot(day, range_start, range_end, busy, duration, anchor_minutes, padding)
        if slot is not None:
            return slot
    return None


def _scored_slot(
    day: datetime,
    range_start: datetime,
    range_end: datetime,
    busy: list[tuple[datetime, datetime]],
    duration: timedelta,
    anchor_minutes: int,
    padding: timedelta,
) -> tuple[datetime, datetime] | None:
    anchor = day + timedelta(minutes=anchor_minutes)
    step = timedelta(minutes=_GRID_MINUTES)
    start = _ceil_to_grid(range_start, day)
    best: tuple[float, datetime, datetime] | None = None
    while start + duration <= range_end:
        end = start + duration
        if _is_clear(start - padding, end + padding, busy):
            score = abs((start - anchor).total_seconds()) / 60
            if _overlaps_meal(day, start, end):
                score += _MEAL_PENALTY
            if best is None or score < best[0]:
                best = (score, start, end)
        start += step
    return (best[1], best[2]) if best else None


def _ceil_to_grid(moment: datetime, day: datetime) -> datetime:
    """The first quarter hour (counted from this day's midnight) at or after `moment`."""
    minutes = (moment - day).total_seconds() / 60
    return day + timedelta(minutes=_GRID_MINUTES * math.ceil(minutes / _GRID_MINUTES))


def _is_clear(start: datetime, end: datetime, busy: list[tuple[datetime, datetime]]) -> bool:
    return all(not (busy_start < end and start < busy_end) for busy_start, busy_end in busy)


def _overlaps_meal(day: datetime, start: datetime, end: datetime) -> bool:
    return any(
        start < day + timedelta(minutes=meal_end) and day + timedelta(minutes=meal_start) < end
        for meal_start, meal_end in _MEALS
    )
