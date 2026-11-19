"""Pulls the user's real calendar window — shared by intent parsing (grounds
the model in what's actually on the calendar) and by action confirmation
(re-checks an event the user is about to confirm still exists).
"""

from datetime import datetime, timedelta, timezone

from app.calendar.google_calendar import GoogleCalendarClient

# How far around "now" to pull events for resolving references like "my 3pm"
# or "next Thursday" against the user's real calendar.
CONTEXT_WINDOW_PAST = timedelta(days=1)
CONTEXT_WINDOW_FUTURE = timedelta(days=14)


async def fetch_calendar_context(
    calendar: GoogleCalendarClient, additional_window: tuple[datetime, datetime] | None = None
) -> tuple[dict, set[str]]:
    """`additional_window` is what's currently displayed on the Dashboard,
    if the client sent one — a command like "move that meeting" referring
    to a week the user navigated to (rather than "now") needs that week's
    events actually present here, not just the default window around now.
    """
    now = datetime.now(timezone.utc)
    window_start = now - CONTEXT_WINDOW_PAST
    window_end = now + CONTEXT_WINDOW_FUTURE
    if additional_window is not None:
        window_start = min(window_start, additional_window[0])
        window_end = max(window_end, additional_window[1])
    events = await calendar.list_events(window_start, window_end)
    calendar_context = {"now": now.isoformat(), "events": events}
    # Every event id, plus each recurring series' master id (recurringEventId).
    # A whole-series update/delete targets that master, which the expanded
    # singleEvents list never includes as its own item.
    existing_event_ids = {event["id"] for event in events}
    existing_event_ids.update(
        event["recurringEventId"] for event in events if event.get("recurringEventId")
    )
    return calendar_context, existing_event_ids
