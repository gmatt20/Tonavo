"""IntentParser interface. The intent layer is the real product and
is NOT meant to be swapped casually, but we still keep it behind an interface so
it can be benchmarked against alternatives before the model choice is locked in.
"""

from abc import ABC, abstractmethod

from app.schemas.actions import IntentResult
from app.intent.calendar_view import CalendarView
from app.intent.conversation import ConversationTurn


class IntentParser(ABC):
    @abstractmethod
    async def parse(
        self, transcript: str, calendar_context: dict, user_timezone: str,
        conversation: list[ConversationTurn] | None = None, calendar_view: CalendarView | None = None,
    ) -> IntentResult:
        """Map a final transcript + calendar context to a typed list of actions.

        user_timezone is an IANA name (e.g. "America/Los_Angeles") — resolving
        "Thursday" or deciding what day a timestamp falls on has to happen in
        the user's own timezone, not UTC or whatever timezone the model might
        otherwise guess.

        conversation contains only recent turns from the currently open widget.
        It is reference material; fresh calendar state still decides what exists.

        calendar_view is the day/week/month/year currently shown on the
        Dashboard, if the client sent one — a grounding tiebreaker for vague
        references like "that meeting" or a bare weekday, not an override of
        anything the user explicitly names.
        """
        raise NotImplementedError
