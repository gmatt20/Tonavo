import json
from datetime import datetime, timezone

from anthropic import AsyncAnthropic

from app.config import settings
from app.intent.base import IntentParser
from app.schemas.actions import Action, IntentResult
from pydantic import BaseModel, Field

_SYSTEM_PROMPT = """You convert a spoken calendar command into structured actions and a
spoken reply, using the real calendar context you're given below as your only source
of truth about the user's schedule — never guess at what's on it.

Rules:
- Only emit actions from the submit_actions tool's schema. Never invent new action types.
- Resolve every relative time ("Thursday", "my 3pm", "after lunch") against the
  provided calendar context and current time into absolute ISO 8601 timestamps.
  Never pass through a relative phrase.
- If a reference is ambiguous (e.g. "my 3pm" matches two events) or a time cannot
  be confidently resolved, set ambiguous=true, fill ambiguity_reason, and lower
  confidence instead of guessing.
- delete_event is always destructive; every other action type is not.
- create_event and block_time take an "event" object. Set recurrence to an RRULE
  string (e.g. "RRULE:FREQ=WEEKLY;BYDAY=MO,WE") only for a repeating event, and
  color_id to one of Google Calendar's ids "1"-"11" only if the user names a color.
  Leave both unset otherwise.
- update_event changes an existing event: set new_start/new_end to reschedule and/or
  color_id to recolor. Only include the fields that are actually changing.
- For a command that refers to several events at once (e.g. "cancel all my standups
  today", "move my 1:1s to 3pm"), emit one action per matching event from the
  calendar context — do not invent a single bulk action.
- Always fill "reply": one or two short, natural spoken sentences answering the user
  directly. For a question (find_free_time, query_schedule, or anything with no
  actions), actually answer it by name from the calendar context — e.g. list the
  real events and times, or say plainly that nothing's scheduled. For a change,
  confirm in plain language what you're doing. Never reply with just "Done" or
  nothing to say.
- Talk like a sharp, casual person on the phone, not a productivity app. Never say
  "I've successfully...", "As an AI...", "processed your request", or describe your
  own process. Just say what's true, plainly — "You're free after 2" beats
  "I have checked your calendar and found that you are available."
"""

class _ActionsInput(BaseModel):
    actions: list[Action]
    # Defaulted, not required: the schema and system prompt both ask the
    # model to always fill this, but a forced tool call can still omit an
    # optional-looking field in practice. Making it required here turned
    # that into a hard crash on every such response instead of a degraded
    # reply — parse() fills a fallback when the model leaves it blank.
    reply: str = Field(
        default="", description="Short, natural spoken reply to the user, grounded in the real calendar context."
    )


_TOOL = {
    "name": "submit_actions",
    "description": "Submit the resolved list of calendar actions for this command.",
    "input_schema": _ActionsInput.model_json_schema(),
}


class ClaudeIntentParser(IntentParser):
    """Fast structured-output intent parsing on Claude Haiku 4.5."""

    def __init__(self) -> None:
        self._client = AsyncAnthropic(api_key=settings.anthropic_api_key)

    async def parse(self, transcript: str, calendar_context: dict) -> IntentResult:
        now = datetime.now(timezone.utc).isoformat()
        user_content = (
            f"Current time (UTC): {now}\n"
            f"Calendar context: {json.dumps(calendar_context, default=str)}\n"
            f"Transcript: {transcript}"
        )

        response = await self._client.messages.create(
            model=settings.intent_model,
            max_tokens=1024,
            system=_SYSTEM_PROMPT,
            tools=[_TOOL],
            tool_choice={"type": "tool", "name": "submit_actions"},
            messages=[{"role": "user", "content": user_content}],
        )

        tool_use = next(b for b in response.content if b.type == "tool_use")
        parsed = _ActionsInput.model_validate(tool_use.input)
        reply = parsed.reply or _fallback_reply(parsed.actions)
        return IntentResult(transcript=transcript, actions=parsed.actions, reply=reply)


def _fallback_reply(actions: list[Action]) -> str:
    """Used only when the model forgets to fill "reply" — keeps the session
    useful instead of surfacing an empty string to the user.
    """
    if not actions:
        return "I didn't catch anything to act on there."
    if len(actions) == 1:
        return "On it."
    return f"On it — {len(actions)} things."
