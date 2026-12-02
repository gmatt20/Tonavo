"""Checks every proposed action against the real calendar before it is applied:
conflicts, ambiguity, and destructive ops always require confirmation.
"""

from datetime import datetime
from enum import Enum

from pydantic import BaseModel

from app.calendar.conflicts import (
    describe_clashes,
    event_interval,
    expand_occurrences,
    latest_event_end,
    overlapping_events,
)
from app.schemas.actions import Action, BlockTime, CreateEvent, DeleteEvent, UpdateEvent


class ValidationStatus(str, Enum):
    OK = "ok"
    NEEDS_CONFIRMATION = "needs_confirmation"
    #: The model could not tell what was meant. Nothing is offered to confirm —
    #: a guess is not something to approve — the user answers the question.
    NEEDS_CLARIFICATION = "needs_clarification"
    REJECTED = "rejected"


class ValidatedAction(BaseModel):
    action: Action
    status: ValidationStatus
    reason: str | None = None


def _series_master(event_id: str, events: list[dict]) -> tuple[str, str] | None:
    """The master id and calendar for the series an event id belongs to.

    Accepts either the series id itself (an occurrence's `recurringEventId`)
    or one occurrence's own id, since the model may name either. Returns None
    when the id isn't part of a repeating series at all.
    """
    for event in events:
        if event.get("recurringEventId") == event_id:
            return event_id, event.get("calendarId", "primary")
    for event in events:
        if event.get("id") == event_id and event.get("recurringEventId"):
            return event["recurringEventId"], event.get("calendarId", "primary")
    return None


class ActionValidator:
    def validate(
        self, action: Action, existing_event_ids: set[str], events: list[dict] | None = None
    ) -> ValidatedAction:
        # An update/delete targets whichever calendar actually holds the
        # event. Resolve that here from the fresh context (the events now
        # carry their `calendarId`), so the eventual write and its undo both
        # hit the right calendar — including a shared/non-primary one, and
        # even when the model flagged the reference ambiguous (a confirm must
        # still know where the event lives). Google event ids are only unique
        # within a calendar, so this is also what disambiguates two events
        # that happen to share an id.
        if isinstance(action, (UpdateEvent, DeleteEvent)):
            if action.scope == "series":
                # Point the action at the series master, whichever of its
                # occurrences the model named, so the write changes the whole
                # series instead of one instance — or failing outright, since
                # the master id never appears in the expanded list.
                master = _series_master(action.event_id, events or [])
                if master is None:
                    return ValidatedAction(
                        action=action,
                        status=ValidationStatus.REJECTED,
                        reason=f"Event {action.event_id} is not part of a repeating series.",
                    )
                action.event_id, action.calendar_id = master
            else:
                owner = next(
                    (event.get("calendarId", "primary") for event in (events or []) if event.get("id") == action.event_id),
                    None,
                )
                if owner is not None:
                    action.calendar_id = owner

        if action.ambiguous:
            return ValidatedAction(
                action=action,
                status=ValidationStatus.NEEDS_CLARIFICATION,
                reason=action.ambiguity_reason or "I'm not sure what you meant. Could you say it another way?",
            )

        if isinstance(action, (UpdateEvent, DeleteEvent)) and action.event_id not in existing_event_ids:
            return ValidatedAction(
                action=action,
                status=ValidationStatus.REJECTED,
                reason=f"Event {action.event_id} not found on the calendar.",
            )

        if action.is_destructive:
            return ValidatedAction(
                action=action,
                status=ValidationStatus.NEEDS_CONFIRMATION,
                # Surfaced to the user verbatim as the reply (see
                # _final_reply), so it reads as speech, not a log line.
                reason="That one's permanent — confirm and I'll delete it.",
            )

        clashes, clashing, recurring = _clashes_for(action, events or [])
        if clashes:
            return ValidatedAction(
                action=action,
                status=ValidationStatus.NEEDS_CONFIRMATION,
                reason=describe_clashes(
                    clashes, clashing_occurrences=clashing, recurring=recurring
                ),
            )

        return ValidatedAction(action=action, status=ValidationStatus.OK)

    def validate_all(
        self, actions: list[Action], existing_event_ids: set[str], events: list[dict] | None = None
    ) -> list[ValidatedAction]:
        return [self.validate(a, existing_event_ids, events) for a in actions]


def proposed_interval(action: Action, events: list[dict]) -> tuple[datetime, datetime] | None:
    """When the action would actually occupy the calendar. An update may
    move only one edge, so the side it leaves alone is read back off the
    event being moved rather than guessed.
    """
    match action:
        case CreateEvent() | BlockTime():
            return (action.event.start, action.event.end)
        case UpdateEvent():
            if action.new_start is None and action.new_end is None:
                return None  # a pure recolor occupies no new time
            original = next((e for e in events if e.get("id") == action.event_id), None)
            existing = event_interval(original) if original else None
            start = action.new_start or (existing[0] if existing else None)
            end = action.new_end or (existing[1] if existing else None)
            if start is None or end is None:
                return None
            if action.new_start is not None and action.new_end is None and existing is not None:
                # Moved, not resized: carry the original duration along.
                end = start + (existing[1] - existing[0])
            return (start, end)
        case _:
            return None


def _clashes_for(action: Action, events: list[dict]) -> tuple[list[dict], int, bool]:
    """The existing commitments this action would collide with, how many of
    its occurrences collide, and whether it repeats at all — a repeating
    event is usually fine on most dates and wrong on a few.
    """
    interval = proposed_interval(action, events)
    if interval is None:
        return ([], 0, False)
    horizon = latest_event_end(events)
    if horizon is None:
        return ([], 0, False)  # nothing fetched to collide with

    recurrence = action.event.recurrence if isinstance(action, (CreateEvent, BlockTime)) else None
    occurrences = expand_occurrences(interval[0], interval[1], recurrence, through=horizon)
    ignoring = action.event_id if isinstance(action, UpdateEvent) else None
    ignoring_calendar = action.calendar_id if isinstance(action, UpdateEvent) else None

    seen: dict[str, dict] = {}
    clashing = 0
    for start, end in occurrences:
        found = overlapping_events(
            start, end, events, ignoring_event_id=ignoring, ignoring_calendar_id=ignoring_calendar
        )
        if found:
            clashing += 1
        for event in found:
            seen.setdefault(event.get("id") or str(id(event)), event)
    return (list(seen.values()), clashing, recurrence is not None)
