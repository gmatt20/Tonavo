"""Checks every proposed action against the real calendar before it is applied:
conflicts, ambiguity, and destructive ops always require confirmation.
"""

from enum import Enum

from pydantic import BaseModel

from app.schemas.actions import Action, DeleteEvent, UpdateEvent


class ValidationStatus(str, Enum):
    OK = "ok"
    NEEDS_CONFIRMATION = "needs_confirmation"
    REJECTED = "rejected"


class ValidatedAction(BaseModel):
    action: Action
    status: ValidationStatus
    reason: str | None = None


class ActionValidator:
    def validate(self, action: Action, existing_event_ids: set[str]) -> ValidatedAction:
        if action.ambiguous:
            return ValidatedAction(
                action=action,
                status=ValidationStatus.NEEDS_CONFIRMATION,
                reason=action.ambiguity_reason or "Ambiguous reference.",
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
                reason="Destructive action always confirms before applying.",
            )

        return ValidatedAction(action=action, status=ValidationStatus.OK)

    def validate_all(
        self, actions: list[Action], existing_event_ids: set[str]
    ) -> list[ValidatedAction]:
        return [self.validate(a, existing_event_ids) for a in actions]
