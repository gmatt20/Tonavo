"""How a command reaches the agent, and what happens when the agent can't finish."""

from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

import pytest

from app import clock
from app.agent import loop
from app.agent.loop import AgentUnavailable, history, run_agent
from app.config import settings
from app.intent.conversation import parse_conversation
from app.main import _resolve_command
from evals.sim.world import World


@pytest.fixture
def agent_mode(monkeypatch):
    monkeypatch.setattr(settings, "resolver", "agent")


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
@patch("app.main.run_agent", new_callable=AsyncMock)
async def test_the_agent_answers_when_it_is_the_resolver(mock_agent, mock_parse, agent_mode):
    mock_agent.return_value = {"transcript": "hi", "actions": [], "reply": "Hello."}

    message = await _resolve_command("hi", MagicMock(), {"events": []}, set(), "UTC", [], None, False)

    assert message["reply"] == "Hello."
    mock_parse.assert_not_awaited()


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
@patch("app.main.run_agent", new_callable=AsyncMock)
async def test_an_agent_that_fails_before_changing_anything_falls_back(mock_agent, mock_parse, agent_mode):
    from app.schemas.actions import IntentResult

    mock_agent.side_effect = AgentUnavailable("overloaded")
    mock_parse.return_value = IntentResult(transcript="hi", actions=[], reply="Hi from one-shot.")

    message = await _resolve_command("hi", MagicMock(), {"events": []}, set(), "UTC", [], None, False)

    assert message["reply"] == "Hi from one-shot."


async def test_an_agent_that_fails_after_a_change_reports_it_instead_of_falling_back(monkeypatch):
    # Falling back after a write would let a second resolver make the same change.
    world = World()
    world.add("Dentist", 4, 15, 1)
    tool_call = SimpleNamespace(type="tool_use", id="t1", name="create_event",
                                input={"title": "Gym", "start": "2026-11-17T07:00", "end": "2026-11-17T08:00"})
    first = SimpleNamespace(content=[tool_call], usage=None, stop_reason="tool_use")
    client = MagicMock()
    client.messages.create = AsyncMock(side_effect=[first, RuntimeError("connection reset")])
    monkeypatch.setattr(loop, "_anthropic", lambda: client)

    with clock.frozen_at(world.now):
        message = await run_agent("gym tomorrow at 7", world.client, world.tz, [])

    assert [r["status"] for r in message["actions"]] == ["applied"]
    assert "couldn't finish" in message["reply"]


def test_history_numbers_the_changes_that_can_be_undone():
    turns = parse_conversation([{
        "kind": "confirmation", "transcript": "Confirmed the pending actions.", "reply": "Done.",
        "outcomes": [{"action": {"type": "delete_event", "confidence": 1, "event_id": "evt7"}, "status": "applied",
                      "event_id": "evt7", "undo": {"type": "restore_event", "event": {"summary": "Dinner"}}}],
    }])

    messages, changes = history(turns)

    assert list(changes) == ["c1"]
    assert changes["c1"]["undo"]["type"] == "restore_event"
    assert "c1 delete_event" in messages[-1]["content"]


def test_a_held_change_is_not_offered_for_undo():
    turns = parse_conversation([{
        "kind": "command", "transcript": "cancel it", "reply": "Confirm?",
        "outcomes": [{"action": {"type": "delete_event", "confidence": 1, "event_id": "evt7"},
                      "status": "needs_confirmation", "event_id": "evt7"}],
    }])

    _, changes = history(turns)

    assert changes == {}
