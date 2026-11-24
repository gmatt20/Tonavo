"""Lets the client preview what's actually on the calendar for a given
window — the Dashboard's calendar-preview card. Separate from the voice
pipeline's own context-gathering in main.py, which fetches a fixed window
to ground intent parsing rather than an arbitrary one a client asks for.
"""

import logging
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException
from googleapiclient.errors import HttpError

from app.auth.dependencies import current_user
from app.calendar.google_calendar import GoogleCalendarClient, NoLinkedGoogleAccount, google_error_detail

router = APIRouter(prefix="/calendar", tags=["calendar"])
logger = logging.getLogger("tonavo")


@router.get("/preview")
async def preview(start: datetime, end: datetime, user: dict = Depends(current_user)) -> dict:
    try:
        calendar = await GoogleCalendarClient.for_user(user["id"])
    except NoLinkedGoogleAccount as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc

    try:
        events = await calendar.list_events(start, end)
    except HttpError as exc:
        detail = google_error_detail(exc)
        logger.warning("Calendar preview failed: %s", detail)
        raise HTTPException(status_code=502, detail=detail) from exc

    return {"events": events}
