"""The agent loop: read, act, check, reply.

Each step the model sees the conversation so far and the results of its last
tool calls, and either calls more tools or finishes with what to say. The
reply is written after the work, from what the tools reported — so it can't
describe a change that didn't happen.

Returns the same message `/commands/text` always has (transcript, actions,
reply, focus_window), so the app doesn't change.
"""

from __future__ import annotations

from collections.abc import Awaitable, Callable

from anthropic import AsyncAnthropic

from app.agent.prompt import SYSTEM_PROMPT
from app.agent.session import AgentSession
from app.agent.tools import TOOLS
from app.config import settings
from app.intent.claude import _add_usage, _usage_counts
from app.intent.conversation import ConversationTurn

MAX_STEPS = 8


class AgentUnavailable(Exception):
    """The agent failed before changing anything, so another resolver can safely run."""
#: Tools whose "Done" means the change happened as described, so a reply written
#: alongside them is true once they all succeed.
_PLAIN_WRITES = {"create_event", "update_event", "undo_change"}
_client: AsyncAnthropic | None = None

_STATUS = {
    "search_events": "Looking through your calendar…",
    "get_event": "Checking the details…",
    "find_free_time": "Finding open time…",
    "create_event": "Adding it…",
    "update_event": "Updating your calendar…",
    "delete_event": "Getting that ready to remove…",
    "propose_plan": "Planning it out…",
    "undo_change": "Putting it back…",
    "confirm_pending": "Confirming…",
}


def _anthropic() -> AsyncAnthropic:
    global _client
    if _client is None:
        _client = AsyncAnthropic(api_key=settings.anthropic_api_key)
    return _client


def _outcome_note(outcome, titles: dict[str, str]) -> str:
    action = outcome.action.model_dump(mode="json", exclude_none=True)
    kind = action.get("type", "")
    named = titles.get(action.get("event_id", "")) or titles.get((outcome.event_id or ""))
    what = (action.get("event") or {}).get("title") or action.get("new_title") or named or action.get("event_id", "")
    if named and action.get("event_id"):
        what = f"'{named}' ({action['event_id']})"
    when = (action.get("event") or {}).get("start") or action.get("new_start") or ""
    ident = f" id {outcome.event_id}" if outcome.event_id else ""
    return f"{kind} {what} {when}{ident}: {outcome.status}".strip()


def history(conversation: list[ConversationTurn],
            titles: dict[str, str] | None = None) -> tuple[list[dict], dict[str, dict]]:
    """Earlier turns as the model sees them — what was said and what actually
    happened — and every applied change that can be undone, by id (c1, c2 …)."""
    messages: list[dict] = []
    changes: dict[str, dict] = {}
    for turn in conversation:
        said = turn.transcript if turn.kind == "command" else f"({turn.transcript})"
        messages.append({"role": "user", "content": said})
        notes = []
        for outcome in turn.outcomes:
            note = _outcome_note(outcome, titles or {})
            if outcome.status == "applied" and outcome.undo:
                change_id = f"c{len(changes) + 1}"
                changes[change_id] = {"undo": outcome.undo, "summary": note,
                                      "action": outcome.action.model_dump(mode="json")}
                note = f"{change_id} {note}"
            notes.append(note)
        reply = turn.reply or "(no reply)"
        if notes:
            reply += "\n[What happened: " + "; ".join(notes) + "]"
        messages.append({"role": "assistant", "content": reply})
    return messages, changes


def _focus_window(results: list[dict]) -> dict | None:
    times = []
    for result in results:
        action = result["action"]
        event = action.get("event") or {}
        for key in (event.get("start"), event.get("end"), action.get("new_start"), action.get("new_end"),
                    action.get("window_start"), action.get("window_end")):
            if key:
                times.append(key)
    return {"start": min(times), "end": max(times)} if times else None


def _settled(uses, results) -> bool:
    """Every change in this step happened exactly as asked."""
    return (all(use.name in _PLAIN_WRITES for use in uses)
            and all(not r["is_error"] and r["content"].startswith("Done") for r in results))


def held_in_last_turn(conversation: list[ConversationTurn]) -> list[dict]:
    """What the previous reply left waiting for the user's confirmation."""
    if not conversation or conversation[-1].kind != "command":
        return []
    return [o.action.model_dump(mode="json") for o in conversation[-1].outcomes if o.status == "needs_confirmation"]


async def run_agent(
    transcript: str,
    calendar,
    tz: str,
    conversation: list[ConversationTurn],
    calendar_view=None,
    *,
    usage=None,
    model: str | None = None,
    effort: str | None = None,
    on_status: Callable[[str], Awaitable[None]] | None = None,
    events: list[dict] | None = None,
    with_trace: bool = False,
):
    session = AgentSession(calendar, tz, held=held_in_last_turn(conversation), said=transcript)
    await session.load(events)
    # Earlier turns refer to events by id; name them from the calendar just read.
    earlier, session.changes = history(conversation, session.titles())
    messages = earlier + [
        {"role": "user", "content": f"{session.brief(calendar_view)}\n\nThe user says: {transcript}"},
    ]
    system = [{"type": "text", "text": SYSTEM_PROMPT, "cache_control": {"type": "ephemeral"}}]
    tokens: dict | None = None
    trace: list[dict] = []
    reply = ""
    effort = effort or settings.agent_effort
    for step in range(MAX_STEPS):
        extra = {"output_config": {"effort": effort}} if effort else {}
        if settings.agent_thinking == "disabled":
            extra["thinking"] = {"type": "disabled"}
        try:
            response = await _anthropic().messages.create(
                model=model or settings.agent_model, max_tokens=4096, system=system, tools=TOOLS,
                messages=messages, **extra,
            )
        except Exception as exc:
            if not session.writes:
                raise AgentUnavailable(str(exc)) from exc
            # Some changes already happened: say so rather than retrying elsewhere.
            reply = "I made some of those changes but couldn't finish. Here's where your calendar stands."
            break
        tokens = _add_usage(tokens, _usage_counts(response))
        messages.append({"role": "assistant", "content": response.content})
        uses = [block for block in response.content if block.type == "tool_use" and block.name != "say"]
        said = next((block for block in response.content if block.type == "tool_use" and block.name == "say"), None)
        text = " ".join(block.text for block in response.content if block.type == "text").strip()
        if not uses:
            reply = (said.input.get("text", "") if said else "") or text
            trace.append({"step": step, "calls": step + 1})
            break
        if on_status is not None:
            await on_status(_STATUS.get(uses[-1].name, "Working on it…"))
        results, steps = await session.run_batch(uses)
        trace += [{"step": step, **s} for s in steps]
        if said is not None and _settled(uses, results):
            # Fast path: the reply came with the changes and every one of them
            # happened as asked, so it is true as written — no second call.
            reply = said.input.get("text", "")
            trace.append({"step": step, "calls": step + 1, "fast_path": True})
            break
        if said is not None:
            results.append({"type": "tool_result", "tool_use_id": said.id, "is_error": False,
                            "content": "Not said: not everything went as planned. Reply again with what happened."})
        messages.append({"role": "user", "content": results})
    else:
        reply = "I couldn't finish that in one go. Here's where it stands on your calendar."
    if usage is not None:
        usage.tokens = tokens or {}
    message: dict = {"transcript": transcript, "actions": session.results,
                     "reply": reply or "Done."}
    if focus := _focus_window(session.results):
        message["focus_window"] = focus
    return (message, trace) if with_trace else message
