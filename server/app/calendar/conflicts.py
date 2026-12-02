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
into individual instances. A newly *proposed* recurring event does need
expanding, which is what `expand_occurrences` is for: "six weekend shifts"
has to be checked occurrence by occurrence, since the clash is rarely on
the first one.
"""

from datetime import datetime

from dateutil.rrule import rrulestr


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


def is_negotiable(event: dict) -> bool:
    """Whether this is something Tonavo could reasonably offer to move.

    Nothing here is certainty — it's the difference between a commitment
    that involves other people and a block the user made for themselves.
    Anyone else on the invite makes moving it a social act, not a
    scheduling one, and an occurrence of a repeating series can't be moved
    without raising what to do about the rest of the series. Both stay
    fixed; a solo one-off is fair to offer.
    """
    attendees = event.get("attendees") or []
    if any(not attendee.get("self") for attendee in attendees):
        return False
    return not event.get("recurringEventId")


def event_interval(event: dict) -> tuple[datetime, datetime] | None:
    start = _event_time(event.get("start"))
    end = _event_time(event.get("end"))
    return (start, end) if start and end else None


#: A recurrence with no COUNT or UNTIL repeats forever; expansion is bounded
#: by the calendar window anyway, so this only guards a pathological rule.
MAX_OCCURRENCES = 200


def expand_occurrences(
    start: datetime,
    end: datetime,
    recurrence: str | None,
    *,
    through: datetime,
) -> list[tuple[datetime, datetime]]:
    """Every occurrence of a proposed event that begins at or before
    `through`, each carrying the first instance's duration.

    A rule we cannot parse falls back to the single first instance rather
    than failing the command — the RRULE is model-generated, so a malformed
    one should cost conflict coverage, not the whole request.
    """
    if not recurrence:
        return [(start, end)]

    duration = end - start
    try:
        rule = rrulestr(recurrence, dtstart=start)
    except (ValueError, TypeError):
        return [(start, end)]

    occurrences: list[tuple[datetime, datetime]] = []
    for occurrence_start in rule:
        if occurrence_start > through:
            break
        occurrences.append((occurrence_start, occurrence_start + duration))
        if len(occurrences) >= MAX_OCCURRENCES:
            break
    return occurrences or [(start, end)]


def latest_event_end(events: list[dict]) -> datetime | None:
    """How far ahead conflicts can be detected at all — past the last event
    we fetched there is nothing to compare an occurrence against.
    """
    ends = [interval[1] for event in events if (interval := event_interval(event))]
    return max(ends) if ends else None


def overlapping_events(
    start: datetime,
    end: datetime,
    events: list[dict],
    *,
    ignoring_event_id: str | None = None,
    ignoring_calendar_id: str | None = None,
) -> list[dict]:
    """Every real commitment already occupying any part of `start`-`end`.

    `ignoring_event_id` excludes the event being moved, so rescheduling
    something never reports the event clashing with its own old slot. When it
    names a series master, every occurrence of that series is excluded too, so
    a whole-series move doesn't clash with its own previous instances. When
    `ignoring_calendar_id` is also given, only an event matching *both* is
    ignored — event ids are only unique within a calendar, so a same-id event
    on another calendar must still count.
    """
    clashes = []
    for event in events:
        if ignoring_event_id is not None and (
            event.get("id") == ignoring_event_id
            or event.get("recurringEventId") == ignoring_event_id
        ):
            if ignoring_calendar_id is None or event.get("calendarId", "primary") == ignoring_calendar_id:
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


def describe_clashes(
    clashes: list[dict],
    *,
    clashing_occurrences: int = 1,
    recurring: bool = False,
) -> str:
    """A reason the user can actually act on — what they are already
    committed to, at what time, so they can confirm or say "move it".

    A repeating event is described by the days it clashes on ("on Tuesdays,
    starting Dec 8"), never by a count: how many occurrences were checked is
    an accident of how far ahead the calendar was read, so "2 clash" would
    be a number the user cannot see or check, and wrong the week after.
    """
    first = clashes[0]
    title = first.get("summary") or "an existing event"
    interval = event_interval(first)
    when = ""
    if interval is not None:
        start, end = interval
        when = f" ({_clock(start)}–{_clock(end)})"

    # This becomes the whole reply the user hears (see main._final_reply),
    # so it has to say what the clash is *and* that nothing has happened yet.
    nudge = " Nothing's booked yet — confirm if you want it anyway."

    if recurring:
        if clashing_occurrences == 1:
            return f"That clashes with “{title}”{when} on {_day(first)}." + nudge
        return (
            f"That clashes with “{title}”{when} on {_weekdays(clashes)}, starting {_day(first)}."
            + nudge
        )

    if len(clashes) == 1:
        if is_negotiable(first):
            # Worth saying out loud: the user may not remember this is
            # just their own block, and moving it is the better answer.
            return (
                f"That overlaps “{title}”{when}. Nothing's booked yet — "
                "confirm to double up, or say the word and I'll move that instead."
            )
        return f"That overlaps “{title}”{when}, already on your calendar." + nudge
    others = len(clashes) - 1
    plural = "event" if others == 1 else "events"
    return (
        f"That overlaps “{title}”{when} and {others} other {plural} "
        "already on your calendar." + nudge
    )


def _weekdays(clashes: list[dict]) -> str:
    """The weekdays the clashing events fall on, as "Tuesdays" or
    "Tuesdays and Thursdays", in the order they first come up.
    """
    names: list[str] = []
    for event in clashes:
        interval = event_interval(event)
        if interval and (name := interval[0].strftime("%A") + "s") not in names:
            names.append(name)
    if not names:
        return "several days"
    return names[0] if len(names) == 1 else ", ".join(names[:-1]) + " and " + names[-1]


def _day(event: dict) -> str:
    interval = event_interval(event)
    return interval[0].strftime("%b %-d") if interval else "that day"


def _clock(value: datetime) -> str:
    """Formatted in the event's own offset, which is the timezone the user
    sees it in on their calendar.
    """
    return value.strftime("%I:%M %p").lstrip("0")
