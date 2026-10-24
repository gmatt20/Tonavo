"""Lets the client preview what's actually on the calendar for a given
window — the Dashboard's calendar-preview card. Separate from the voice
pipeline's own context-gathering in main.py, which fetches a fixed window
to ground intent parsing rather than an arbitrary one a client asks for.
"""

import asyncio
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException
from googleapiclient.errors import HttpError

from app.auth.dependencies import current_user
from app.calendar.google_calendar import GoogleCalendarClient, NoLinkedGoogleAccount

router = APIRouter(prefix="/calendar", tags=["calendar"])


@router.get("/preview")
async def preview(start: datetime, end: datetime, user: dict = Depends(current_user)) -> dict:
    try:
        calendar = await GoogleCalendarClient.for_user(user["id"])
    except NoLinkedGoogleAccount as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc

    try:
        events = await asyncio.to_thread(calendar.list_events, start, end)
    except HttpError as exc:
        raise HTTPException(status_code=502, detail=f"Google Calendar error: {exc.reason}") from exc

    return {"events": events}
