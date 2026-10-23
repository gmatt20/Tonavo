"""The typed action vocabulary. The intent LLM may only emit actions from this schema.

Every action carries resolved absolute times (never raw "Thursday"), target event
IDs where applicable, and a confidence/ambiguity flag so the validator and client
know when to ask the user instead of acting silently.
"""

from datetime import datetime
from enum import Enum
from typing import Annotated, Literal

from pydantic import BaseModel, Field


class ActionType(str, Enum):
    CREATE_EVENT = "create_event"
    MOVE_EVENT = "move_event"
    DELETE_EVENT = "delete_event"
    BLOCK_TIME = "block_time"
    FIND_FREE_TIME = "find_free_time"
    QUERY_SCHEDULE = "query_schedule"


class ActionBase(BaseModel):
    type: ActionType
    confidence: float = Field(ge=0.0, le=1.0)
    ambiguous: bool = False
    ambiguity_reason: str | None = None
    is_destructive: bool = False


class CreateEvent(ActionBase):
    type: Literal[ActionType.CREATE_EVENT] = ActionType.CREATE_EVENT
    title: str
    start: datetime
    end: datetime
    is_destructive: Literal[False] = False


class MoveEvent(ActionBase):
    type: Literal[ActionType.MOVE_EVENT] = ActionType.MOVE_EVENT
    event_id: str
    new_start: datetime
    new_end: datetime
    is_destructive: Literal[False] = False


class DeleteEvent(ActionBase):
    type: Literal[ActionType.DELETE_EVENT] = ActionType.DELETE_EVENT
    event_id: str
    is_destructive: Literal[True] = True


class BlockTime(ActionBase):
    type: Literal[ActionType.BLOCK_TIME] = ActionType.BLOCK_TIME
    title: str
    start: datetime
    end: datetime
    is_destructive: Literal[False] = False


class FindFreeTime(ActionBase):
    type: Literal[ActionType.FIND_FREE_TIME] = ActionType.FIND_FREE_TIME
    window_start: datetime
    window_end: datetime
    duration_minutes: int
    is_destructive: Literal[False] = False


class QuerySchedule(ActionBase):
    type: Literal[ActionType.QUERY_SCHEDULE] = ActionType.QUERY_SCHEDULE
    window_start: datetime
    window_end: datetime
    is_destructive: Literal[False] = False


Action = Annotated[
    CreateEvent | MoveEvent | DeleteEvent | BlockTime | FindFreeTime | QuerySchedule,
    Field(discriminator="type"),
]


class IntentResult(BaseModel):
    transcript: str
    actions: list[Action]
