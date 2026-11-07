"""Finds real time clashes between a proposed action and what is already on
the user's calendar.

The point is not to flag every overlap — it is to catch the case where the
user is already committed somewhere else at that time and would not realise
it. So this deliberately ignores overlaps that are not real commitments:
all-day events (a "Vacation" spanning the week is not a 2pm conflict),
anything Google marks transparent/"free", and invitations the user has
declined. Back-to-back is not a clash either: an event ending exactly when
the next begins is normal scheduling, so the overlap test is strict.

Existing recurring series need no special handling here — the calendar
window is fetched with singleEvents=True, so they arrive already expanded
into individual instances. A *newly proposed* recurring event is the open
case: only its first instance is checked today.
"""

from datetime import datetime


def _event_time(value: dict | None) -> datetime | None:
    """Timed events only. An all-day event carries `date` instead of
    `dateTime` and returns None, which drops it from conflict checking.
    """
    if not value:
        return None
    raw = value.get("dateTime")
    return datetime.fromisoformat(raw) if raw else None


def _is_a_real_commitment(event: dict) -> bool:
    if event.get("transparency") == "transparent":
        return False
    for attendee in event.get("attendees") or []:
        if attendee.get("self") and attendee.get("responseStatus") == "declined":
            return False
    return True


def event_interval(event: dict) -> tuple[datetime, datetime] | None:
    start = _event_time(event.get("start"))
    end = _event_time(event.get("end"))
    return (start, end) if start and end else None


def overlapping_events(
    start: datetime,
    end: datetime,
    events: list[dict],
    *,
    ignoring_event_id: str | None = None,
) -> list[dict]:
    """Every real commitment already occupying any part of `start`-`end`.

    `ignoring_event_id` excludes the event being moved, so rescheduling
    something never reports the event clashing with its own old slot.
    """
    clashes = []
    for event in events:
        if ignoring_event_id is not None and event.get("id") == ignoring_event_id:
            continue
        if not _is_a_real_commitment(event):
            continue
        interval = event_interval(event)
        if interval is None:
            continue
        existing_start, existing_end = interval
        if start < existing_end and existing_start < end:
            clashes.append(event)
    return clashes


def describe_clashes(clashes: list[dict]) -> str:
    """A reason the user can actually act on — what they are already
    committed to, at what time, so they can confirm or say "move it".
    """
    first = clashes[0]
    title = first.get("summary") or "an existing event"
    interval = event_interval(first)
    when = ""
    if interval is not None:
        start, end = interval
        when = f" ({_clock(start)}–{_clock(end)})"
    if len(clashes) == 1:
        return f"This clashes with “{title}”{when}, already on your calendar."
    others = len(clashes) - 1
    plural = "event" if others == 1 else "events"
    return (
        f"This clashes with “{title}”{when} and {others} other {plural} "
        "already on your calendar."
    )


def _clock(value: datetime) -> str:
    """Formatted in the event's own offset, which is the timezone the user
    sees it in on their calendar.
    """
    return value.strftime("%I:%M %p").lstrip("0")
