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


# --- the reply contract -------------------------------------------------------

from app.agent.loop import HEADLINE_MAX, shape_reply  # noqa: E402


def test_a_short_headline_passes_through_untouched():
    assert shape_reply("Moved your dentist to Thursday at 11.", "") == ("Moved your dentist to Thursday at 11.", "")


def test_a_paragraph_in_the_headline_keeps_its_first_sentence_and_moves_the_rest_to_details():
    headline, details = shape_reply(
        "For Friday you have about seven and a half hours booked. I'd move Internship Applications to 2 PM, "
        "keep the Mock Technical Interview at 1, and leave 4 to 5 open.",
        "The LeetCode series stays.",
    )

    assert headline == "For Friday you have about seven and a half hours booked."
    assert details.startswith("I'd move Internship Applications") and details.endswith("The LeetCode series stays.")


def test_abbreviations_are_not_sentence_ends():
    # Regression: "Which one: Dr. Patel …" was cut after "Dr.", losing the question.
    question = ("Next week you have Dr. Patel on Thursday at 10 and the dentist on Wednesday at 8; which one should "
                "I move to the afternoon?")

    headline, details = shape_reply(question)

    assert "Dr. Patel" in headline or len(question) <= HEADLINE_MAX
    assert "?" in headline + details and not details.startswith("Patel")


def test_two_short_sentences_stay_together():
    assert shape_reply("Moved it to Thursday. Undo is in the app.") == ("Moved it to Thursday. Undo is in the app.", "")


def test_one_endless_sentence_is_cut_at_a_word_and_nothing_is_lost():
    long = "Your week has " + " and ".join(f"event number {i}" for i in range(40))

    headline, details = shape_reply(long)

    assert len(headline) <= HEADLINE_MAX and headline.endswith("…")
    assert (headline[:-1] + " " + details).split() == long.split()


async def test_a_paused_turn_is_sent_back_and_continued(monkeypatch):
    world = World()
    paused = SimpleNamespace(content=[SimpleNamespace(type="server_tool_use", id="s1", name="web_search", input={})],
                             usage=None, stop_reason="pause_turn")
    say = SimpleNamespace(type="tool_use", id="t1", name="say", input={"headline": "Found three events."})
    done = SimpleNamespace(content=[say], usage=None, stop_reason="tool_use")
    client = MagicMock()
    client.messages.create = AsyncMock(side_effect=[paused, done])
    monkeypatch.setattr(loop, "_anthropic", lambda: client)

    with clock.frozen_at(world.now):
        message = await run_agent("any tech events this week?", world.client, world.tz, [])

    assert message["headline"] == "Found three events." and message["reply"] == "Found three events."
    # The same list is appended to after the call, so read it as a whole: the paused
    # turn went back unchanged, immediately followed by the continuation.
    history_sent = client.messages.create.await_args_list[1].kwargs["messages"]
    assert [m["content"] for m in history_sent[-2:]] == [paused.content, done.content]


# --- web search budget, sources and memory ------------------------------------

def _scripted(monkeypatch, *responses):
    client = MagicMock()
    client.messages.create = AsyncMock(side_effect=list(responses))
    monkeypatch.setattr(loop, "_anthropic", lambda: client)
    return client


def _reply(headline, **tool_input):
    uses = [SimpleNamespace(type="tool_use", id="r", name="say", input={"headline": headline})]
    return SimpleNamespace(content=uses, usage=None, stop_reason="tool_use")


def _tool_names(client):
    return {t.get("name") for t in client.messages.create.await_args.kwargs["tools"]}


async def test_web_tools_are_offered_while_there_is_search_budget(monkeypatch):
    from app.usage import CommandUsage

    world = World()
    client = _scripted(monkeypatch, _reply("Hi."))
    with clock.frozen_at(world.now):
        await run_agent("hi", world.client, world.tz, [], usage=CommandUsage("u1", "text"))

    assert {"web_search", "web_fetch"} <= _tool_names(client)


async def test_web_tools_are_withheld_once_the_daily_search_budget_is_spent(monkeypatch):
    from app import rate_limit
    from app.usage import CommandUsage

    monkeypatch.setattr(rate_limit, "search_limiter", rate_limit.RateLimiter(rate_limit.Quota(1, rate_limit.DAY)))
    rate_limit.spend_searches("u1", 1)
    world = World()
    client = _scripted(monkeypatch, _reply("I can't search right now."))
    with clock.frozen_at(world.now):
        await run_agent("find tech events", world.client, world.tz, [], usage=CommandUsage("u1", "text"))

    assert not {"web_search", "web_fetch"} & _tool_names(client)
    asked = next(m for m in client.messages.create.await_args.kwargs["messages"] if m["role"] == "user")
    assert "unavailable" in asked["content"]


async def test_searches_the_model_makes_are_counted_against_the_budget(monkeypatch):
    from app import rate_limit
    from app.usage import CommandUsage

    world = World()
    searched = SimpleNamespace(
        content=[SimpleNamespace(type="tool_use", id="r", name="say", input={"headline": "Found it."})],
        usage=SimpleNamespace(input_tokens=10, output_tokens=5, server_tool_use=SimpleNamespace(
            web_search_requests=2, web_fetch_requests=1)),
        stop_reason="tool_use")
    _scripted(monkeypatch, searched)
    usage = CommandUsage("u1", "text")
    with clock.frozen_at(world.now):
        await run_agent("find it", world.client, world.tz, [], usage=usage)

    assert len(rate_limit.search_limiter._hits["u1"]) == 2
    assert usage.tokens["web_search_requests"] == 2 and usage.tokens["web_fetch_requests"] == 1


async def test_sources_prefer_pages_actually_read(monkeypatch):
    world = World()
    content = [
        SimpleNamespace(type="web_search_tool_result", content=[
            SimpleNamespace(url="https://a.example", title="A"), SimpleNamespace(url="https://b.example", title="B")]),
        SimpleNamespace(type="web_fetch_tool_result", content=SimpleNamespace(
            url="https://b.example", content=SimpleNamespace(title="B page"))),
        SimpleNamespace(type="tool_use", id="r", name="say", input={"headline": "Found it."}),
    ]
    _scripted(monkeypatch, SimpleNamespace(content=content, usage=None, stop_reason="tool_use"))
    with clock.frozen_at(world.now):
        message = await run_agent("where is it", world.client, world.tz, [])

    assert message["sources"] == [{"url": "https://b.example", "title": "B page"}]


async def test_what_the_user_tells_it_to_remember_goes_back_to_the_app(monkeypatch):
    world = World()
    remember = SimpleNamespace(type="tool_use", id="m", name="remember", input={"fact": "Into AI agents"})
    _scripted(monkeypatch,
              SimpleNamespace(content=[remember], usage=None, stop_reason="tool_use"),
              _reply("Noted."))
    with clock.frozen_at(world.now):
        message = await run_agent("I'm into AI agents", world.client, world.tz, [], profile=["Lives in Irvine"])

    assert message["memory"] == {"remember": ["Into AI agents"], "forget": []}


async def test_what_the_app_remembers_is_shown_to_the_model(monkeypatch):
    world = World()
    client = _scripted(monkeypatch, _reply("Sure."))
    with clock.frozen_at(world.now):
        await run_agent("plan my evening", world.client, world.tz, [], profile=["Lives in Irvine, CA"])

    first = next(m for m in client.messages.create.await_args_list[0].kwargs["messages"] if m["role"] == "user")["content"]
    assert "What you know about the user" in first and "Lives in Irvine, CA" in first
