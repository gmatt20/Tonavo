"""The agent loop: read, act, check, reply.

Each step the model sees the conversation so far and the results of its last
tool calls, and either calls more tools or finishes with what to say. The
reply is written after the work, from what the tools reported — so it can't
describe a change that didn't happen.

Returns the same message `/commands/text` always has (transcript, actions,
reply, focus_window), so the app doesn't change.
"""

from __future__ import annotations

import re

from collections.abc import Awaitable, Callable

from anthropic import AsyncAnthropic

from app.agent.prompt import SYSTEM_PROMPT
from app.agent.session import AgentSession
from app.agent.tools import TOOLS, web_tools
from app.rate_limit import can_search, spend_searches
from app.config import settings
from app.intent.claude import _add_usage, _usage_counts
from app.intent.conversation import ConversationTurn

MAX_STEPS = 10
#: The pill shows one line; anything longer moves into details.
HEADLINE_MAX = 120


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
    "propose_changes": "Working out some options…",
    "remember": "Noting that…",
    "forget": "Forgetting that…",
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


_ABBREVIATIONS = {"dr", "mr", "mrs", "ms", "prof", "st", "ave", "vs", "etc", "e.g", "i.e", "a.m", "p.m", "jr", "sr"}


def _first_sentence_end(text: str) -> int:
    """Index just past the first real sentence end, or -1. "Dr. Patel" is not one."""
    for match in re.finditer(r"[.!?](?=\s+[A-Z0-9\"'(])", text):
        word = re.search(r"([A-Za-z.]+)$", text[: match.start()])
        if match.group() == "." and word and (word.group(1).lower() in _ABBREVIATIONS or len(word.group(1)) == 1):
            continue
        return match.end()
    return -1


def shape_reply(headline: str, details: str = "") -> tuple[str, str]:
    """One short headline and the rest as details, whatever the model sent.

    The headline is what the pill shows. One that runs past HEADLINE_MAX keeps
    its first sentence and moves the rest below; one long sentence is cut at a
    word. Nothing is dropped, so no surface ever has to fit an essay.
    """
    headline, details = (headline or "").strip(), (details or "").strip()
    if len(headline) <= HEADLINE_MAX:
        return headline, details
    end = _first_sentence_end(headline)
    first, rest = (headline[:end], headline[end:].strip()) if 0 < end <= HEADLINE_MAX else (headline, "")
    if len(first) > HEADLINE_MAX:
        space = first.rfind(" ", 0, HEADLINE_MAX - 1)
        first, rest = first[:space].rstrip(",;:") + "…", (first[space + 1:] + " " + rest).strip()
    return first, " ".join(p for p in (rest, details) if p)


def _sources(content) -> tuple[list[dict], list[dict]]:
    """Pages the model read (fetched) and pages it saw in search results."""
    read, seen = [], []
    for block in content:
        if block.type == "web_fetch_tool_result":
            result = getattr(block, "content", None)
            url = getattr(result, "url", None)
            title = getattr(getattr(getattr(result, "content", None), "title", None), "__str__", lambda: None)()
            if url:
                read.append({"url": url, "title": title or url})
        elif block.type == "web_search_tool_result" and isinstance(getattr(block, "content", None), list):
            seen += [{"url": r.url, "title": getattr(r, "title", None) or r.url}
                     for r in block.content if getattr(r, "url", None)]
    return read, seen


def _said(block) -> tuple[str, str]:
    data = block.input or {}
    return data.get("headline") or data.get("text") or "", data.get("details") or ""


def _settled(uses, results) -> bool:
    """Every change in this step happened exactly as asked."""
    return (all(use.name in _PLAIN_WRITES for use in uses)
            and all(not r["is_error"] and r["content"].startswith("Done") for r in results))


def held_in_last_turn(conversation: list[ConversationTurn]) -> list[dict]:
    """What the previous reply left waiting for the user: held changes and proposals."""
    if not conversation or conversation[-1].kind != "command":
        return []
    return [o.action.model_dump(mode="json") for o in conversation[-1].outcomes
            if o.status in ("needs_confirmation", "proposed")]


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
    profile: list[str] | None = None,
    with_trace: bool = False,
):
    session = AgentSession(calendar, tz, held=held_in_last_turn(conversation), said=transcript)
    session.profile = list(profile or [])
    await session.load(events)
    user_id = usage.user_id if usage is not None else None
    # Web tools only while there's budget left: a server-side search can't be
    # refused after it runs, so the cap works by not offering it.
    web = settings.web_search_enabled and (user_id is None or can_search(user_id))
    tools = TOOLS + web_tools(tz, settings.web_search_max_uses, settings.web_fetch_max_uses) if web else TOOLS
    read, seen = [], []
    # Earlier turns refer to events by id; name them from the calendar just read.
    earlier, session.changes = history(conversation, session.titles())
    note = "" if web or not settings.web_search_enabled else "\nWeb search is unavailable right now (daily limit)."
    messages = earlier + [
        {"role": "user", "content": f"{session.brief(calendar_view)}{note}\n\nThe user says: {transcript}"},
    ]
    system = [{"type": "text", "text": SYSTEM_PROMPT, "cache_control": {"type": "ephemeral"}}]
    tokens: dict | None = None
    trace: list[dict] = []
    reply, details = "", ""
    effort = effort or settings.agent_effort
    for step in range(MAX_STEPS):
        extra = {"output_config": {"effort": effort}} if effort else {}
        if settings.agent_thinking == "disabled":
            extra["thinking"] = {"type": "disabled"}
        try:
            response = await _anthropic().messages.create(
                model=model or settings.agent_model, max_tokens=4096, system=system, tools=tools,
                messages=messages, **extra,
            )
        except Exception as exc:
            if not session.writes:
                raise AgentUnavailable(str(exc)) from exc
            # Some changes already happened: say so rather than retrying elsewhere.
            reply = "I made some of those changes but couldn't finish. Here's where your calendar stands."
            break
        counts = _usage_counts(response) or {}
        tokens = _add_usage(tokens, counts)
        if user_id is not None and counts.get("web_search_requests"):
            spend_searches(user_id, counts["web_search_requests"])
        got_read, got_seen = _sources(response.content)
        read, seen = read + got_read, seen + got_seen
        server_uses = [b for b in response.content if b.type == "server_tool_use"]
        session.used_web |= bool(server_uses)
        trace += [{"step": step, "tool": b.name, "input": b.input, "result": "(server)"} for b in server_uses]
        messages.append({"role": "assistant", "content": response.content})
        if response.stop_reason == "pause_turn":
            # A long server-side step (a web search) paused: send it back as is.
            continue
        uses = [block for block in response.content if block.type == "tool_use" and block.name != "say"]
        said = next((block for block in response.content if block.type == "tool_use" and block.name == "say"), None)
        text = " ".join(block.text for block in response.content if block.type == "text").strip()
        if not uses:
            reply, details = _said(said) if said else (text, "")
            trace.append({"step": step, "calls": step + 1})
            break
        if on_status is not None:
            await on_status(_STATUS.get(uses[-1].name, "Working on it…"))
        results, steps = await session.run_batch(uses)
        trace += [{"step": step, **s} for s in steps]
        if said is not None and _settled(uses, results):
            # Fast path: the reply came with the changes and every one of them
            # happened as asked, so it is true as written — no second call.
            reply, details = _said(said)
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
    headline, details = shape_reply(reply or "Done.", details)
    # `reply` stays the headline so older clients keep working.
    message: dict = {"transcript": transcript, "actions": session.results, "reply": headline, "headline": headline}
    if details:
        message["details"] = details
    # Pages it read first; search hits only if it read none.
    sources = list({s["url"]: s for s in (read or seen[:3])}.values())[:5]
    if sources:
        message["sources"] = sources
    if session.remembered or session.forgotten:
        message["memory"] = {"remember": session.remembered, "forget": session.forgotten}
    if focus := _focus_window(session.results):
        message["focus_window"] = focus
    return (message, trace) if with_trace else message
