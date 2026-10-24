"""Pulls the user's real calendar window — shared by intent parsing (grounds
the model in what's actually on the calendar) and by action confirmation
(re-checks an event the user is about to confirm still exists).
"""

import asyncio
from datetime import datetime, timedelta, timezone

from app.calendar.google_calendar import GoogleCalendarClient

# How far around "now" to pull events for resolving references like "my 3pm"
# or "next Thursday" against the user's real calendar.
CONTEXT_WINDOW_PAST = timedelta(days=1)
CONTEXT_WINDOW_FUTURE = timedelta(days=14)


async def fetch_calendar_context(calendar: GoogleCalendarClient) -> tuple[dict, set[str]]:
    now = datetime.now(timezone.utc)
    events = await asyncio.to_thread(
        calendar.list_events, now - CONTEXT_WINDOW_PAST, now + CONTEXT_WINDOW_FUTURE
    )
    calendar_context = {"now": now.isoformat(), "events": events}
    existing_event_ids = {event["id"] for event in events}
    return calendar_context, existing_event_ids
