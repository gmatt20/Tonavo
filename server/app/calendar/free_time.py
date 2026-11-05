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
