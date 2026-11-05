"""The window and granularity currently shown on the Dashboard, supplied by
the client so the agent can resolve "that meeting," "Wednesday," or
"Thursday afternoon" against whatever's actually on screen — not just a
generic default. Same trust level as conversation history (app/intent/
conversation.py): reference context only, never proof an event exists or
permission to act.
"""

from datetime import datetime
from typing import Literal

from pydantic import BaseModel


class CalendarView(BaseModel):
    mode: Literal["day", "week", "month", "year"]
    window_start: datetime
    window_end: datetime


def parse_calendar_view(value: object) -> CalendarView | None:
    if value is None:
        return None
    return CalendarView.model_validate(value)
