"""Bounded context for one open widget conversation, supplied by the client.

This is reference material, never proof that an event exists or permission to
apply an action. Fresh calendar context and normal validation remain authoritative.
"""

import json
from typing import Literal

from pydantic import BaseModel, Field, TypeAdapter

from app.schemas.actions import Action
from app.schemas.undo import UndoAction

MAX_CONVERSATION_TURNS = 6
MAX_CONVERSATION_BYTES = 24_000


class ConversationOutcome(BaseModel):
    action: Action | UndoAction
    status: Literal["applied", "ok", "needs_confirmation", "needs_clarification", "proposed", "rejected", "failed"]
    reason: str | None = Field(default=None, max_length=2000)
    event_id: str | None = Field(default=None, max_length=1024)
    #: The inverse of an applied change, so "put it back" can restore it exactly.
    #: Loosely typed here; validated as an UndoAction only when it is used.
    undo: dict | None = None


class ConversationTurn(BaseModel):
    kind: Literal["command", "confirmation", "undo", "redo"] = "command"
    transcript: str = Field(max_length=4000)
    reply: str = Field(max_length=4000)
    outcomes: list[ConversationOutcome] = Field(default_factory=list, max_length=20)


_turns = TypeAdapter(list[ConversationTurn])


MAX_PROFILE_FACTS = 30
MAX_FACT_CHARS = 200


def parse_profile(value: object) -> list[str]:
    """What the app remembers about the user, as short facts it sends along."""
    if not isinstance(value, list):
        return []
    facts = [str(f).strip()[:MAX_FACT_CHARS] for f in value if isinstance(f, str) and str(f).strip()]
    return facts[:MAX_PROFILE_FACTS]


def parse_conversation(value: object) -> list[ConversationTurn]:
    if not isinstance(value, list) or len(value) > MAX_CONVERSATION_TURNS:
        raise ValueError("Invalid conversation context.")
    if len(json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode("utf-8")) > MAX_CONVERSATION_BYTES:
        raise ValueError("Conversation context is too large.")
    return _turns.validate_python(value)
