import json
from datetime import datetime, timezone

from anthropic import AsyncAnthropic

from app.config import settings
from app.intent.base import IntentParser
from app.schemas.actions import Action, IntentResult
from pydantic import BaseModel

_SYSTEM_PROMPT = """You convert a spoken calendar command into structured actions.

Rules:
- Only emit actions from the submit_actions tool's schema. Never invent new action types.
- Resolve every relative time ("Thursday", "my 3pm", "after lunch") against the
  provided calendar context and current time into absolute ISO 8601 timestamps.
  Never pass through a relative phrase.
- If a reference is ambiguous (e.g. "my 3pm" matches two events) or a time cannot
  be confidently resolved, set ambiguous=true, fill ambiguity_reason, and lower
  confidence instead of guessing.
- delete_event is always destructive; every other action type is not.
"""

class _ActionsInput(BaseModel):
    actions: list[Action]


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
        return IntentResult(transcript=transcript, actions=parsed.actions)
