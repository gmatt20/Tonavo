"""The ways a command can be resolved, behind one signature, so evaluation can
compare them on identical conversations.

Each pipeline takes what the app sends (transcript, conversation, time zone)
and returns the message the app receives — the same dict `/commands/text`
answers with — plus the tokens it spent and a trace of what it did.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from app.calendar.context import fetch_calendar_context
from app.usage import CommandUsage


@dataclass
class Outcome:
    message: dict
    tokens: dict = field(default_factory=dict)
    trace: list[dict] = field(default_factory=list)


async def oneshot(transcript: str, world, conversation, model: str | None = None, profile=None) -> Outcome:
    """Today's production path: one forced tool call, then validate and apply."""
    from app import main
    from app.config import settings

    settings.resolver = "oneshot"  # the router would otherwise send this to the agent
    context, ids = await fetch_calendar_context(world.client, None, world.tz)
    usage = CommandUsage("eval", "text")
    message = await main._resolve_command(
        transcript, world.client, context, ids, world.tz, conversation, None, False, usage=usage,
    )
    trace = [{"tool": a["action"]["type"], "status": a["status"]} for a in message["actions"]]
    return Outcome(message, usage.tokens, trace)


async def agent(transcript: str, world, conversation, model: str | None = None, profile=None) -> Outcome:
    """The tool-using agent loop."""
    import os

    from app.agent.loop import run_agent

    from app.config import settings

    settings.agent_thinking = os.environ.get("AGENT_THINKING", settings.agent_thinking)
    usage = CommandUsage("eval", "text")
    message, trace = await run_agent(
        transcript, world.client, world.tz, conversation, None, usage=usage, model=model, with_trace=True,
        effort=os.environ.get("AGENT_EFFORT") or None, profile=profile,
    )
    return Outcome(message, usage.tokens, trace)


PIPELINES = {"oneshot": oneshot, "agent": agent}
