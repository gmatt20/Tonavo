"""Finds real, deterministic gaps in the already-fetched calendar context for
a find_free_time action — the model resolves *which* window to search
("Thursday afternoon" -> absolute bounds), this fills in *what's actually
open* within it from the real calendar, not the model's own arithmetic.
Keeps "highlight candidate times" trustworthy: the client ends up painting
exactly what's really free, never something an LLM guessed at.

All-day events are deliberately excluded from what counts as "busy" here —
whether an all-day entry (a holiday, a birthday, "WFH") should block a
specific-time suggestion is a judgment call, not something a lightweight
gap-finder should guess at either.
"""

from datetime import datetime, timedelta

MAX_CANDIDATE_SLOTS = 3


def find_candidate_slots(
    window_start: datetime, window_end: datetime, duration_minutes: int, events: list[dict]
) -> list[dict]:
    duration = timedelta(minutes=duration_minutes)
    if duration <= timedelta(0) or window_end <= window_start:
        return []

    busy = sorted(
        (start, end)
        for start, end in (_event_span(event) for event in events)
        if start is not None and end is not None and end > window_start and start < window_end
    )
    # Clip each busy span to the search window so a meeting that starts
    # before (or ends after) the window doesn't eat more of it than it
    # actually occupies within the range being searched.
    busy = [(max(start, window_start), min(end, window_end)) for start, end in busy]

    slots: list[dict] = []
    cursor = window_start
    for start, end in busy:
        if start - cursor >= duration:
            slots.append({"start": cursor, "end": cursor + duration})
            if len(slots) >= MAX_CANDIDATE_SLOTS:
                return slots
        cursor = max(cursor, end)
    if window_end - cursor >= duration:
        slots.append({"start": cursor, "end": cursor + duration})
    return slots[:MAX_CANDIDATE_SLOTS]


#: Alternatives are only offered inside these hours. Any gap counts as
#: "free" to a gap-finder, including 3am — but a free hour in the middle of
#: the night is not an alternative anybody wants offered. The upper bound
#: stays late enough to still suggest the hour after an evening shift ends.
REASONABLE_START_HOUR = 7
REASONABLE_END_HOUR = 23


def find_alternative_slots(
    start: datetime,
    end: datetime,
    events: list[dict],
    *,
    now: datetime,
    ignoring_event_id: str | None = None,
) -> list[dict]:
    """Openings on the same day, long enough for something that just
    clashed — so a conflict can offer a way forward instead of only saying
    no.

    Offers the time in each gap *closest to what was actually asked for*,
    not the start of the gap: against a 6-10pm clash, "5pm" and "10pm" are
    the useful answers, while the 7am that happens to begin the same free
    stretch is not. Never offers a time that has already passed, and never
    one outside waking hours.

    `ignoring_event_id` drops the event being moved, which would otherwise
    block every alternative by sitting in its own way.
    """
    duration = end - start
    if duration <= timedelta(0):
        return []

    midnight = start.replace(hour=0, minute=0, second=0, microsecond=0)
    moment = now.astimezone(start.tzinfo) if start.tzinfo else now
    window_start = max(midnight + timedelta(hours=REASONABLE_START_HOUR), moment)
    window_end = midnight + timedelta(hours=REASONABLE_END_HOUR)
    if window_end - window_start < duration:
        return []

    searchable = events
    if ignoring_event_id is not None:
        searchable = [event for event in events if event.get("id") != ignoring_event_id]

    slots = [
        {"start": moment_in_gap, "end": moment_in_gap + duration}
        for gap_start, gap_end in _free_gaps(window_start, window_end, searchable)
        if gap_end - gap_start >= duration
        # Clamp what they asked for into this gap: as close to their
        # intended time as the gap actually allows.
        for moment_in_gap in [min(max(start, gap_start), gap_end - duration)]
    ]
    slots.sort(key=lambda slot: abs(slot["start"] - start))
    return slots[:MAX_CANDIDATE_SLOTS]


def _free_gaps(
    window_start: datetime, window_end: datetime, events: list[dict]
) -> list[tuple[datetime, datetime]]:
    """Every stretch inside the window with nothing timed on it."""
    busy = sorted(
        (max(span[0], window_start), min(span[1], window_end))
        for span in (_event_span(event) for event in events)
        if span[0] is not None and span[1] is not None
        and span[1] > window_start and span[0] < window_end
    )

    gaps: list[tuple[datetime, datetime]] = []
    cursor = window_start
    for busy_start, busy_end in busy:
        if busy_start > cursor:
            gaps.append((cursor, busy_start))
        cursor = max(cursor, busy_end)
    if cursor < window_end:
        gaps.append((cursor, window_end))
    return gaps


def _event_span(event: dict) -> tuple[datetime | None, datetime | None]:
    return _parse_timed(event.get("start", {})), _parse_timed(event.get("end", {}))


def _parse_timed(time_dict: dict) -> datetime | None:
    """Only a timed (`dateTime`) boundary counts — an all-day event's bare
    `date` has no timezone and can't be compared against the timezone-aware
    window bounds anyway, besides not being "busy" in the sense this cares
    about.
    """
    value = time_dict.get("dateTime")
    if not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
