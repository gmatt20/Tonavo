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
from app.intent.claude import localize_action_times
from app.schemas.actions import Action, DeleteEvent, ProposedBlock, UpdateEvent
from app.schemas.undo import UndoAction

router = APIRouter(prefix="/actions", tags=["actions"])


class ConfirmPayload(BaseModel):
    action: Action
    #: The user's IANA zone. The action made a round trip through JSON, which
    #: keeps only a numeric offset, so this is what lets a repeating event be
    #: booked in the zone the user meant.
    timezone: str | None = None


class UndoPayload(BaseModel):
    undo: UndoAction


class ApplyPlanPayload(BaseModel):
    blocks: list[ProposedBlock]
    calendar_id: str | None = None


@router.post("/apply-plan")
async def apply_plan(payload: ApplyPlanPayload, user: dict = Depends(current_user)) -> dict:
    """Books a whole proposed week as one unit, after the user accepted it.
    Returns a single undo that removes every block it created.
    """
    try:
        calendar = await GoogleCalendarClient.for_user(user["id"])
    except NoLinkedGoogleAccount as exc:
        return {"status": "failed", "reason": str(exc)}
    except HttpError as exc:
        return {"status": "failed", "reason": f"Google Calendar error: {exc.reason}"}

    blocks = [block.model_dump(mode="json") for block in payload.blocks]
    try:
        applied = await asyncio.to_thread(calendar.apply_plan, blocks, payload.calendar_id)
        return {"status": "applied", "undo": applied["undo"]}
    except HttpError as exc:
        return {"status": "failed", "reason": f"Google Calendar error: {exc.reason}"}


@router.post("/confirm")
async def confirm_action(payload: ConfirmPayload, user: dict = Depends(current_user)) -> dict:
    try:
        calendar = await GoogleCalendarClient.for_user(user["id"])
    except NoLinkedGoogleAccount as exc:
        return {"status": "failed", "reason": str(exc)}
    except HttpError as exc:
        return {"status": "failed", "reason": f"Google Calendar error: {exc.reason}"}

    action = payload.action
    if payload.timezone:
        localize_action_times([action], payload.timezone)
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


@router.post("/undo")
async def undo_action(payload: UndoPayload, user: dict = Depends(current_user)) -> dict:
    """Reverses a single previously applied action — the `undo` payload a
    client got back from /ws/voice or an earlier /actions/confirm call,
    handed straight back unchanged.
    """
    try:
        calendar = await GoogleCalendarClient.for_user(user["id"])
    except NoLinkedGoogleAccount as exc:
        return {"status": "failed", "reason": str(exc)}

    try:
        result = await asyncio.to_thread(calendar.undo, payload.undo)
        return {"status": "applied", "undo": result["undo"]}
    except HttpError as exc:
        return {"status": "failed", "reason": f"Google Calendar error: {exc.reason}"}
