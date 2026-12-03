"""The undo vocabulary — one inverse operation per write action, built by
GoogleCalendarClient.apply() and handed back to the client unchanged so a
later POST /actions/undo can run it without the client needing to know
anything about Google Calendar's own event shape. Deliberately separate
from the main Action vocabulary in app/schemas/actions.py: these aren't
things the intent model ever emits, so they carry none of the
confidence/ambiguity/confirmation machinery real actions do — a fresh
undo is always exactly as trusted as the write it's reversing.
"""

from datetime import datetime
from typing import Annotated, Literal

from pydantic import BaseModel, Field


class UndoDeleteEvent(BaseModel):
    """Undoes a create (or block-time) by deleting the event it created."""

    type: Literal["delete_event"] = "delete_event"
    event_id: str
    calendar_id: str = "primary"


class UndoUpdateEvent(BaseModel):
    """Undoes an update by patching the event back to its prior values."""

    type: Literal["update_event"] = "update_event"
    event_id: str
    calendar_id: str = "primary"
    new_start: datetime | None = None
    new_end: datetime | None = None
    new_title: str | None = None
    color_id: str | None = None
    new_location: str | None = None
    new_description: str | None = None
    new_attendees: list[dict] | None = None
    new_recurrence: str | None = None
    new_start_date: str | None = None
    new_end_date: str | None = None


class UndoRestoreEvent(BaseModel):
    """Undoes a delete by re-creating the event from what it looked like
    right before deletion — just the fields needed to recreate it, not the
    full Google resource (read-only fields like its old id can't be reused).
    """

    type: Literal["restore_event"] = "restore_event"
    event: dict
    calendar_id: str = "primary"


class UndoDeletePlan(BaseModel):
    """Undoes an applied plan by deleting every event it created — one unit,
    one undo, however many blocks the plan held."""

    type: Literal["delete_plan"] = "delete_plan"
    calendar_id: str = "primary"
    event_ids: list[str]
    #: The original blocks, kept so undoing this undo can re-create them.
    blocks: list[dict] = Field(default_factory=list)


class UndoRestorePlan(BaseModel):
    """Redoes a plan-delete by re-creating its blocks."""

    type: Literal["restore_plan"] = "restore_plan"
    calendar_id: str = "primary"
    blocks: list[dict]


UndoAction = Annotated[
    UndoDeleteEvent | UndoUpdateEvent | UndoRestoreEvent | UndoDeletePlan | UndoRestorePlan,
    Field(discriminator="type"),
]
