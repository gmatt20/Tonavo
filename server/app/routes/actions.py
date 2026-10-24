"""Applies an action the client held onto from an earlier /ws/voice response,
after the user explicitly approved it. The validator always flags destructive
or ambiguous actions as needs_confirmation rather than applying them blindly
— this is the only path that actually writes one of those to the calendar.
"""

import asyncio

from fastapi import APIRouter, Depends
from googleapiclient.errors import HttpError
from pydantic import BaseModel

from app.auth.dependencies import current_user
from app.calendar.context import fetch_calendar_context
from app.calendar.google_calendar import GoogleCalendarClient, NoLinkedGoogleAccount
from app.schemas.actions import Action, DeleteEvent, UpdateEvent

router = APIRouter(prefix="/actions", tags=["actions"])


class ConfirmPayload(BaseModel):
    action: Action


@router.post("/confirm")
async def confirm_action(payload: ConfirmPayload, user: dict = Depends(current_user)) -> dict:
    try:
        calendar = await GoogleCalendarClient.for_user(user["id"])
    except NoLinkedGoogleAccount as exc:
        return {"status": "failed", "reason": str(exc)}
    except HttpError as exc:
        return {"status": "failed", "reason": f"Google Calendar error: {exc.reason}"}

    action = payload.action
    if isinstance(action, (UpdateEvent, DeleteEvent)):
        # Re-check freshly — time has passed since the action was first
        # proposed, and someone may already have removed the event.
        _, existing_event_ids = await fetch_calendar_context(calendar)
        if action.event_id not in existing_event_ids:
            return {"status": "rejected", "reason": f"Event {action.event_id} not found on the calendar."}

    try:
        applied = await asyncio.to_thread(calendar.apply, action)
        return {"status": "applied", "undo": applied["undo"]}
    except HttpError as exc:
        return {"status": "failed", "reason": f"Google Calendar error: {exc.reason}"}
