"""IntentParser interface. The intent layer is the real product and
is NOT meant to be swapped casually, but we still keep it behind an interface so
it can be benchmarked against alternatives before the model choice is locked in.
"""

from abc import ABC, abstractmethod

from app.schemas.actions import IntentResult


class IntentParser(ABC):
    @abstractmethod
    async def parse(self, transcript: str, calendar_context: dict) -> IntentResult:
        """Map a final transcript + calendar context to a typed list of actions."""
        raise NotImplementedError
