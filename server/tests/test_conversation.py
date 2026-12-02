import json
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from fastapi.testclient import TestClient

from app.intent.claude import ClaudeIntentParser
from app.intent.conversation import MAX_CONVERSATION_BYTES, parse_conversation
from app.main import app
from app.schemas.actions import DeleteEvent, IntentResult, UpdateEvent


CREATED = {
    "transcript": "Book coffee tomorrow at 3",
    "reply": "Coffee is booked.",
    "outcomes": [{
        "action": {
            "type": "create_event", "confidence": 0.99,
            "event": {"title": "Coffee", "start": "2026-11-02T15:00:00-08:00", "end": "2026-11-02T15:30:00-08:00"},
        },
        "status": "applied", "event_id": "coffee-123",
    }],
}


def test_conversation_preserves_created_event_identity_and_actual_status():
    turn = parse_conversation([CREATED])[0]
    assert turn.outcomes[0].event_id == "coffee-123"
    assert turn.outcomes[0].status == "applied"
    assert turn.outcomes[0].action.event.start.isoformat() == "2026-11-02T15:00:00-08:00"


@pytest.mark.parametrize("value", [None, {}, "history", [CREATED] * 7, [{"transcript": "x" * 4001, "reply": ""}]])
def test_conversation_rejects_invalid_or_unbounded_context(value):
    with pytest.raises(ValueError):
        parse_conversation(value)


def test_conversation_bounds_bytes_including_multibyte_text():
    value = [{"transcript": "日" * 3000, "reply": "日" * 3000}] * 2
    assert len(json.dumps(value, ensure_ascii=False).encode()) > MAX_CONVERSATION_BYTES
    with pytest.raises(ValueError, match="too large"):
        parse_conversation(value)


def test_conversation_accepts_confirmation_and_undo_without_action_confidence():
    turns = parse_conversation([{
        "kind": "undo", "transcript": "Undo coffee", "reply": "Undone.",
        "outcomes": [{"action": {"type": "delete_event", "event_id": "coffee-123"}, "status": "applied"}],
    }])
    assert turns[0].kind == "undo"
    assert turns[0].outcomes[0].action.event_id == "coffee-123"


async def test_followup_prompt_contains_outcomes_and_fresh_calendar_without_replaying_history():
    parser = ClaudeIntentParser()
    parser._client = MagicMock()
    parser._client.messages.create = AsyncMock(return_value=SimpleNamespace(content=[SimpleNamespace(
        type="tool_use", input={"actions": [], "reply": "Which event do you mean?"},
    )]))
    failed = {**CREATED, "outcomes": [{**CREATED["outcomes"][0], "status": "failed", "reason": "Write failed."}]}
    fresh = {"events": []}
    result = await parser.parse("Move it to 4 instead", fresh, "America/Los_Angeles", parse_conversation([failed]))
    request = parser._client.messages.create.call_args.kwargs
    content = request["messages"][0]["content"]
    assert '"status": "failed"' in content
    assert '"event_id": "coffee-123"' in content
    assert 'Calendar context: {"events": []}' in content
    assert content.endswith("Current transcript: Move it to 4 instead")
    assert len(request["messages"]) == 1
    assert result.actions == []


class FakeTranscriber:
    async def stream(self, chunks, on_transcript):
        async for _ in chunks:
            pass
        await on_transcript("Move it to 4 instead", True)


@pytest.mark.parametrize("event_exists, ambiguous, destructive, expected_status", [
    (True, False, False, "applied"),
    (False, False, False, "rejected"),
    (True, True, False, "needs_clarification"),
    (True, False, True, "needs_confirmation"),
])
def test_voice_followup_validates_referenced_event_against_fresh_calendar(event_exists, ambiguous, destructive, expected_status):
    action = UpdateEvent(
        confidence=0.99, event_id="coffee-123", ambiguous=ambiguous,
        ambiguity_reason="Which coffee?" if ambiguous else None,
        new_start="2026-11-02T16:00:00-08:00", new_end="2026-11-02T16:30:00-08:00",
    )
    if destructive:
        action = DeleteEvent(confidence=0.99, event_id="coffee-123")
    calendar = MagicMock()
    calendar.apply.return_value = {"undo": {"type": "update_event", "event_id": "coffee-123"}}
    parse = AsyncMock(return_value=IntentResult(transcript="Move it to 4 instead", actions=[action], reply="Moved coffee to 4."))
    fresh = {"events": [{"id": "coffee-123"}] if event_exists else []}
    with (
        patch("app.main._authenticate", AsyncMock(return_value={"id": "user-1"})),
        patch("app.main.GoogleCalendarClient.for_user", AsyncMock(return_value=calendar)),
        patch("app.main.fetch_calendar_context", AsyncMock(return_value=(fresh, {"coffee-123"} if event_exists else set()))),
        patch("app.main.DeepgramTranscriber", FakeTranscriber),
        patch("app.main._intent_parser.parse", parse),
        TestClient(app) as client,
    ):
        def command(context=None):
            with client.websocket_connect("/ws/voice") as ws:
                handshake = {"access_token": "token", "timezone": "America/Los_Angeles"}
                if context is not None:
                    handshake["conversation"] = context
                ws.send_json(handshake)
                ws.send_text("__end__")
                while True:
                    message = ws.receive_json()
                    if message["type"] == "actions":
                        return message

        result = command([CREATED])
        assert result["actions"][0]["status"] == expected_status
        assert parse.call_args.args[1] == fresh
        assert parse.call_args.args[3][0].outcomes[0].event_id == "coffee-123"
        if expected_status != "applied":
            calendar.apply.assert_not_called()
        if not event_exists:
            assert result["reply"] != "Moved coffee to 4."
        # A new widget omits context. No server/global memory may leak in.
        command()
        assert parse.call_args.args[3] == []


def test_invalid_conversation_is_rejected_before_calendar_or_model_access():
    with (
        patch("app.main._authenticate", AsyncMock(return_value={"id": "user-1"})),
        patch("app.main.GoogleCalendarClient.for_user", AsyncMock()) as calendar,
        TestClient(app).websocket_connect("/ws/voice") as ws,
    ):
        ws.send_json({"access_token": "token", "conversation": [CREATED] * 7})
        assert ws.receive_json()["type"] == "error"
        calendar.assert_not_called()
