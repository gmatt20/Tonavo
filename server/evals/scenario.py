"""What a scenario is: a seeded calendar, what the user says, and how to judge it."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Callable

from evals.checks import Check

#: Client gestures between spoken turns, as the app performs them.
CONFIRM = "<confirm>"   # tap Confirm on whatever is held
ACCEPT = "<accept>"     # tap "Add to my calendar" on a proposed plan
APPLY = "<apply>"       # tap "Apply all" on proposed changes


def PICK(index: int) -> str:  # noqa: N802 — reads like the gesture it is
    """Tap the index-th offered opening."""
    return f"<pick:{index}>"


#: Let the simulated user answer the agent's last reply, in character.
SIM = "<sim>"


@dataclass
class Scenario:
    id: str
    tier: int                      # 1 everyday · 2 needs care · 3 multi-step · 4 recovery
    turns: list[str]
    checks: list[Check]
    seed: Callable | None = None   # (world) -> None; defaults to the shared student week
    tags: list[str] = field(default_factory=list)
    note: str = ""
    #: For SIM turns: what the user wants and knows, never shown to the agent.
    user_goal: str = ""
    #: The frozen "now" for this scenario; defaults to Monday 16 Nov 2026, 9 AM Pacific.
    now: object = None
    #: What the app already remembers about the user when the conversation starts.
    profile: list[str] = field(default_factory=list)
