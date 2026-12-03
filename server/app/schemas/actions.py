"""The typed action vocabulary. The intent LLM may only emit actions from this schema.

Every action carries resolved absolute times (never raw "Thursday"), target event
IDs where applicable, and a confidence/ambiguity flag so the validator and client
know when to ask the user instead of acting silently.

Bulk operations ("cancel all my standups") need no special field: the model
already returns a list of actions per command, so it just emits one action per
matching event using the calendar context it was given — safer than a single
"apply to all" flag too, since each one still carries its own confidence and
destructive-confirmation independently.
"""

from datetime import date, datetime
from enum import Enum
from typing import Annotated, Literal

from pydantic import BaseModel, Field
from pydantic.json_schema import SkipJsonSchema


class ActionType(str, Enum):
    CREATE_EVENT = "create_event"
    UPDATE_EVENT = "update_event"
    DELETE_EVENT = "delete_event"
    BLOCK_TIME = "block_time"
    FIND_FREE_TIME = "find_free_time"
    QUERY_SCHEDULE = "query_schedule"
    PLAN_WEEK = "plan_week"


class Attendee(BaseModel):
    """A guest to invite. The email is required — Google can't invite someone
    by name alone — and the intent model is told never to invent an address.
    """

    email: str = Field(
        description="Guest's email address: only one the user gave or one that "
        "already appears in the calendar context, never a guessed address."
    )


class EventDetails(BaseModel):
    """Mirrors the Google Calendar event fields we let the model set. Shared
    by every action that creates or changes an event — one place to extend
    as Google Calendar's own capabilities grow, instead of duplicating
    fields like recurrence or color across each action type separately.
    """

    title: str
    start: datetime
    end: datetime
    recurrence: str | None = Field(
        default=None,
        description='RRULE string for a repeating event, e.g. "RRULE:FREQ=WEEKLY;BYDAY=MO,WE". Omit for a one-time event.',
    )
    color_id: str | None = Field(
        default=None,
        description='Google Calendar\'s predefined event color, "1" through "11". Omit to use the calendar default.',
    )
    attendees: list[Attendee] | None = Field(
        default=None,
        description="Guests to invite. Omit unless the user wants other people on "
        "the event; use only an email they gave or one already in the calendar context.",
    )
    location: str | None = Field(
        default=None, description="Where the event happens, when the user names a place."
    )
    description: str | None = Field(
        default=None, description="Notes or agenda for the event, when the user gives any."
    )


class ActionBase(BaseModel):
    type: ActionType
    confidence: float = Field(ge=0.0, le=1.0)
    ambiguous: bool = False
    ambiguity_reason: str | None = None
    is_destructive: bool = False


class CreateEvent(ActionBase):
    type: Literal[ActionType.CREATE_EVENT] = ActionType.CREATE_EVENT
    event: EventDetails
    is_destructive: Literal[False] = False


class UpdateEvent(ActionBase):
    """Reschedule, rename, recolor, or any mix — every change is optional, so a
    pure rename or recolor doesn't require a time change.
    """

    type: Literal[ActionType.UPDATE_EVENT] = ActionType.UPDATE_EVENT
    event_id: str
    calendar_id: str = "primary"
    scope: Literal["occurrence", "series"] = Field(
        default="occurrence",
        description='Set "series" to change the whole repeating series this event belongs to, '
        'instead of just the one occurrence — e.g. "move all my standups to 10".',
    )
    new_start: datetime | None = None
    new_end: datetime | None = None
    new_title: str | None = Field(
        default=None,
        description="Rename the event — or the whole series with scope \"series\". Leave unset when "
        "the title is not changing.",
    )
    color_id: str | None = None
    # Set only by the agent's tools and by undo, never by the one-shot model:
    # every field in its schema changes how it answers, so these stay out of it.
    new_location: SkipJsonSchema[str | None] = None
    new_description: SkipJsonSchema[str | None] = None
    #: The full guest list after the change, not a delta.
    new_attendees: SkipJsonSchema[list[Attendee] | None] = None
    #: A replacement RRULE ("RRULE:FREQ=WEEKLY;BYDAY=FR"); on a one-off event it
    #: makes it repeat, and "" makes a repeating event one-off again (undo).
    new_recurrence: SkipJsonSchema[str | None] = None
    #: New dates for an all-day event (end exclusive, as Google stores it).
    new_start_date: SkipJsonSchema[date | None] = None
    new_end_date: SkipJsonSchema[date | None] = None
    is_destructive: Literal[False] = False


class DeleteEvent(ActionBase):
    type: Literal[ActionType.DELETE_EVENT] = ActionType.DELETE_EVENT
    event_id: str
    calendar_id: str = "primary"
    scope: Literal["occurrence", "series"] = Field(
        default="occurrence",
        description='Set "series" to cancel the whole repeating series, not just one occurrence.',
    )
    is_destructive: Literal[True] = True


class BlockTime(ActionBase):
    type: Literal[ActionType.BLOCK_TIME] = ActionType.BLOCK_TIME
    event: EventDetails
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


class PlanGoal(BaseModel):
    """One kind of thing to make room for in the planned week."""

    title: str = Field(description='What to block, e.g. "Gym".')
    count: int = Field(
        default=1, ge=1, le=14,
        description="How many times in the planned window: for a whole week, how many times that week; for a single day, 1.",
    )
    duration_minutes: int = Field(
        default=60, ge=15, le=480, description="How long each block should be, in minutes."
    )
    time_of_day: Literal["morning", "afternoon", "evening", "any"] = Field(
        default="any", description="Roughly when each block should sit."
    )
    preferred_days: list[str] | None = Field(
        default=None,
        description='Optional weekday codes like ["MO", "WE"]; omit for any day.',
    )


class PlanWindow(BaseModel):
    start: datetime
    end: datetime


class ProposedBlock(BaseModel):
    """A concrete block the planner proposed, and what the client sends back
    to accept it. Never emitted by the intent model."""

    title: str
    start: datetime
    end: datetime


class PlanWeek(ActionBase):
    """A goal for a week or a single day, turned into real free-time blocks by the server's
    planner — never booked directly. The response carries the proposed blocks
    for the user to review, adjust, and accept as one unit.
    """

    type: Literal[ActionType.PLAN_WEEK] = ActionType.PLAN_WEEK
    window_start: datetime
    window_end: datetime
    goals: list[PlanGoal]
    keep_free: list[PlanWindow] = Field(default_factory=list)
    is_destructive: Literal[False] = False


Action = Annotated[
    CreateEvent | UpdateEvent | DeleteEvent | BlockTime | FindFreeTime | QuerySchedule | PlanWeek,
    Field(discriminator="type"),
]


class IntentResult(BaseModel):
    transcript: str
    actions: list[Action]
    reply: str
    #: Token counts for the model call that produced this, for cost logging.
    #: Carried on the result, not the parser, so concurrent commands can't mix
    #: theirs up. Never serialized.
    usage: dict[str, int] | None = Field(default=None, exclude=True)
