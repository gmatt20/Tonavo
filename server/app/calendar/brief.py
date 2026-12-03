"""The one thing worth fixing in today's schedule — the small nudge that makes
"what's my day" worth asking every morning without turning into an AI summary
nobody reads.

Deliberately narrow: back-to-back commitments with no buffer, the most common
real problem and the easiest one to fix by voice. The rundown itself already
comes from the model's reply; this only adds the one suggestion on top.
"""

from datetime import datetime, timedelta
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from app import clock
from app.calendar.conflicts import event_interval
from app.schemas.actions import Action, QuerySchedule

#: Less than this between two commitments reads as "back to back."
BUFFER_MINUTES = 10


def morning_fix(
    actions: list[Action], events: list[dict], user_timezone: str, *, now: datetime | None = None
) -> str | None:
    """A short nudge about today — only when the user asked about today and
    something is genuinely back to back. Otherwise None, so a normal answer
    stays a normal answer."""
    zone = _zone(user_timezone)
    moment = now or clock.now(zone)
    if not any(_asks_about_today(action, moment, zone) for action in actions):
        return None
    return _back_to_back(events, moment, zone)


def _asks_about_today(action: Action, moment: datetime, zone: ZoneInfo) -> bool:
    if not isinstance(action, QuerySchedule):
        return False
    start = action.window_start.astimezone(zone)
    end = action.window_end.astimezone(zone)
    # A single day, or a window that at least includes today — not a
    # next-week or next-month query that happens to start before it.
    return start.date() <= moment.date() <= end.date() and end - start <= timedelta(days=2)


def _back_to_back(events: list[dict], moment: datetime, zone: ZoneInfo) -> str | None:
    today = moment.date()
    intervals = sorted(
        interval
        for event in events
        if (interval := event_interval(event)) and interval[0].astimezone(zone).date() == today
    )
    for (start1, end1), (start2, _) in zip(intervals, intervals[1:]):
        if timedelta(0) <= start2 - end1 < timedelta(minutes=BUFFER_MINUTES):
            return (
                f"You're back to back at {_hour(start1, zone)} and {_hour(start2, zone)}"
                " — want me to add a buffer?"
            )
    return None


def _hour(value: datetime, zone: ZoneInfo) -> str:
    return value.astimezone(zone).strftime("%-I %p")


def _zone(user_timezone: str) -> ZoneInfo:
    try:
        return ZoneInfo(user_timezone)
    except (ZoneInfoNotFoundError, ValueError):
        return ZoneInfo("UTC")
