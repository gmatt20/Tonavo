"""A simulated user: answers the agent in character, toward a goal it never states up front.

Real users don't recite every detail in their first sentence. They say
something short, and answer questions when asked. This model plays that part,
so evaluation can test whether the agent asks the right question, uses the
answer, and recovers — instead of scripting the answer to a question the agent
may never ask.
"""

from anthropic import AsyncAnthropic

from app.config import settings

_SYSTEM = """You play a busy person talking to their calendar assistant by voice. You are not an assistant.

Your goal and what you know (the assistant does not know this unless you tell it):
{goal}

Each turn you see the conversation so far. Reply with only what you would say next, as one short spoken \
sentence, the way people actually talk. Answer the assistant's questions using what you know. Don't volunteer \
everything at once, and never mention being simulated. If your goal has been done, or the assistant clearly \
cannot do it, reply with exactly: DONE"""

_client: AsyncAnthropic | None = None


async def next_utterance(goal: str, conversation: list[tuple[str, str]]) -> str | None:
    """What the user says next, or None when they're finished."""
    global _client
    _client = _client or AsyncAnthropic(api_key=settings.anthropic_api_key)
    transcript = "\n".join(f"{who}: {text}" for who, text in conversation)
    response = await _client.messages.create(
        model="claude-haiku-5-5", max_tokens=200, system=_SYSTEM.format(goal=goal),
        output_config={"effort": "low"},
        messages=[{"role": "user", "content": f"Conversation so far:\n{transcript}\n\nWhat do you say next?"}],
    )
    text = " ".join(b.text for b in response.content if b.type == "text").strip()
    # Keep only what would be said: the last line, unquoted.
    said = next((line.strip().strip('"') for line in reversed(text.splitlines()) if line.strip()), "")
    return None if not said or said.upper().startswith("DONE") else said
