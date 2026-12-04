from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from fastapi.testclient import TestClient
from googleapiclient.errors import HttpError

from datetime import timedelta

from app.calendar.google_calendar import NoLinkedGoogleAccount
from app.calendar.planner import PlannedBlock, PlanResult, UnplacedGoal
from app.config import settings
from app.main import (
    _apply_validated,
    _authenticate,
    _compute_focus_window,
    _final_reply,
    _focus_window_label,
    _resolve_command,
    _synthesize_safely,
    app,
)
from app.schemas.actions import CreateEvent, DeleteEvent, EventDetails, FindFreeTime, IntentResult, PlanGoal, PlanWeek, QuerySchedule, UpdateEvent
from app.validator import ValidatedAction, ValidationStatus

NOW = datetime(2026, 11, 1, 15, 0, tzinfo=timezone.utc)
LATER = datetime(2026, 11, 1, 16, 0, tzinfo=timezone.utc)


async def test_authenticate_rejects_missing_token():
    with pytest.raises(ValueError):
        await _authenticate("")


@patch("app.main.verify_session", new_callable=AsyncMock)
async def test_authenticate_returns_the_verified_user(mock_verify):
    mock_verify.return_value = {"id": "user_1", "email": "a@example.com"}

    user = await _authenticate("good-token")

    assert user == {"id": "user_1", "email": "a@example.com"}
    mock_verify.assert_awaited_once_with("good-token")


async def test_apply_validated_applies_ok_write_actions_and_returns_undo():
    calendar = MagicMock()
    calendar.apply.return_value = {"undo": {"type": "delete_event", "event_id": "evt_new"}}
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Focus time", start=NOW, end=LATER))
    validated = [ValidatedAction(action=action, status=ValidationStatus.OK)]

    results = await _apply_validated(calendar, validated, [])

    calendar.apply.assert_called_once_with(action)
    assert results[0]["status"] == "applied"
    assert results[0]["undo"] == {"type": "delete_event", "event_id": "evt_new"}


async def test_apply_validated_applies_multiple_writes_in_order():
    calendar = MagicMock()
    calendar.apply.side_effect = lambda action: {"undo": {"type": "delete_event", "event_id": action.event.title}}

    actions = [
        CreateEvent(confidence=0.9, event=EventDetails(title="A", start=NOW, end=LATER)),
        CreateEvent(confidence=0.9, event=EventDetails(title="B", start=NOW, end=LATER)),
    ]
    validated = [ValidatedAction(action=a, status=ValidationStatus.OK) for a in actions]

    results = await _apply_validated(calendar, validated, [])

    # Both writes ran, results come back in the original action order, and each
    # undo maps to the action that produced it.
    assert [r["action"]["event"]["title"] for r in results] == ["A", "B"]
    assert [r["undo"]["event_id"] for r in results] == ["A", "B"]
    assert calendar.apply.call_count == 2


async def test_apply_validated_reports_a_failed_write_without_crashing():
    calendar = MagicMock()
    resp = SimpleNamespace(status=404, reason="Not Found")
    calendar.apply.side_effect = HttpError(resp, b'{"error": {"message": "not found"}}')
    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW, new_end=LATER)
    validated = [ValidatedAction(action=action, status=ValidationStatus.OK)]

    results = await _apply_validated(calendar, validated, [])

    assert results[0]["status"] == "failed"
    assert "not found" in results[0]["reason"]


async def test_apply_validated_leaves_needs_confirmation_untouched():
    calendar = MagicMock()
    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW, new_end=LATER)
    validated = [
        ValidatedAction(action=action, status=ValidationStatus.NEEDS_CONFIRMATION, reason="Ambiguous.")
    ]

    results = await _apply_validated(calendar, validated, [])

    calendar.apply.assert_not_called()
    assert results[0]["status"] == "needs_confirmation"


async def test_apply_validated_attaches_real_candidate_slots_for_find_free_time():
    calendar = MagicMock()
    action = FindFreeTime(
        confidence=0.9, window_start=NOW, window_end=NOW.replace(hour=20), duration_minutes=60
    )
    validated = [ValidatedAction(action=action, status=ValidationStatus.OK)]
    events = [{
        "start": {"dateTime": NOW.isoformat()}, "end": {"dateTime": LATER.isoformat()},
    }]

    results = await _apply_validated(calendar, validated, events)

    calendar.apply.assert_not_called()
    assert results[0]["candidate_slots"][0]["start"] == LATER.isoformat()


async def test_apply_validated_omits_candidate_slots_when_nothing_is_free():
    calendar = MagicMock()
    action = FindFreeTime(confidence=0.9, window_start=NOW, window_end=LATER, duration_minutes=60)
    validated = [ValidatedAction(action=action, status=ValidationStatus.OK)]
    events = [{"start": {"dateTime": NOW.isoformat()}, "end": {"dateTime": LATER.isoformat()}}]

    results = await _apply_validated(calendar, validated, events)

    assert "candidate_slots" not in results[0]


@patch("app.main.plan_goals")
async def test_apply_validated_proposes_blocks_for_a_plan(mock_plan):
    mock_plan.return_value = PlanResult(blocks=[PlannedBlock("Gym", NOW, LATER)], unplaced=[])
    action = PlanWeek(
        confidence=0.9,
        window_start=NOW,
        window_end=LATER,
        goals=[PlanGoal(title="Gym", count=1, duration_minutes=60)],
    )
    validated = [ValidatedAction(action=action, status=ValidationStatus.OK)]

    results = await _apply_validated(calendar=None, validated=validated, events=[])

    assert results[0]["proposed_blocks"] == [
        {"title": "Gym", "start": NOW.isoformat(), "end": LATER.isoformat()}
    ]
    assert "unplaced" not in results[0]


@patch("app.main.plan_goals")
async def test_apply_validated_reports_goals_that_did_not_fit(mock_plan):
    mock_plan.return_value = PlanResult(
        blocks=[PlannedBlock("Gym", NOW, LATER)],
        unplaced=[UnplacedGoal(title="Guitar", requested=1, placed=0, duration_minutes=30, time_of_day="evening")],
    )
    action = PlanWeek(
        confidence=0.9, window_start=NOW, window_end=LATER,
        goals=[PlanGoal(title="Gym"), PlanGoal(title="Guitar", duration_minutes=30, time_of_day="evening")],
    )
    validated = [ValidatedAction(action=action, status=ValidationStatus.OK)]

    results = await _apply_validated(calendar=None, validated=validated, events=[])

    assert results[0]["unplaced"] == [
        {"title": "Guitar", "requested": 1, "placed": 0, "duration_minutes": 30, "time_of_day": "evening"}
    ]


def test_final_reply_says_what_a_partial_plan_left_out():
    results = [{
        "status": "ok",
        "proposed_blocks": [{"title": "Gym"}],
        "unplaced": [{"title": "Guitar", "requested": 1, "placed": 0, "duration_minutes": 30, "time_of_day": "any"}],
    }]
    reply = _final_reply("Here's a plan around your meetings.", results)
    assert reply.startswith("Here's a plan around your meetings.")
    assert "I couldn't fit Guitar for 30 minutes." in reply


def test_final_reply_drops_the_here_is_your_plan_line_when_nothing_fit():
    results = [{
        "status": "ok",
        "proposed_blocks": [],
        "unplaced": [{"title": "Gym", "requested": 1, "placed": 0, "duration_minutes": 60, "time_of_day": "any"}],
    }]
    reply = _final_reply("Here's your day, take a look.", results)
    assert "Here's your day" not in reply
    assert reply.startswith("I couldn't fit Gym for an hour.")


def test_final_reply_trusts_the_model_when_nothing_failed():
    results = [{"status": "applied"}, {"status": "ok"}]
    assert _final_reply("You have nothing on your calendar today.", results) == (
        "You have nothing on your calendar today."
    )


def test_final_reply_overrides_with_the_real_failure_reason():
    results = [
        {"status": "applied"},
        {"status": "rejected", "reason": "Event evt_9 not found on the calendar."},
    ]
    assert _final_reply("Done!", results) == "Event evt_9 not found on the calendar."


def test_final_reply_dedupes_repeated_failure_reasons():
    results = [
        {"status": "rejected", "reason": "Not found."},
        {"status": "failed", "reason": "Not found."},
    ]
    assert _final_reply("Done!", results) == "Not found."


async def test_synthesize_safely_returns_empty_bytes_on_failure():
    with patch("app.main._speaker.synthesize", new_callable=AsyncMock) as mock_synthesize:
        mock_synthesize.side_effect = RuntimeError("Deepgram is down")
        assert await _synthesize_safely("Done.") == b""


async def test_synthesize_safely_returns_the_audio_on_success():
    with patch("app.main._speaker.synthesize", new_callable=AsyncMock) as mock_synthesize:
        mock_synthesize.return_value = b"mp3-bytes"
        assert await _synthesize_safely("Done.") == b"mp3-bytes"


def test_compute_focus_window_spans_a_create_events_start_and_end():
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Focus time", start=NOW, end=LATER))
    assert _compute_focus_window([action]) == (NOW, LATER)


def test_compute_focus_window_uses_query_schedule_window():
    action = QuerySchedule(confidence=0.9, window_start=NOW, window_end=LATER)
    assert _compute_focus_window([action]) == (NOW, LATER)


def test_compute_focus_window_uses_a_plan_week_window():
    action = PlanWeek(
        confidence=0.9, window_start=NOW, window_end=LATER, goals=[PlanGoal(title="Gym", count=3)]
    )
    assert _compute_focus_window([action]) == (NOW, LATER)


def test_compute_focus_window_spans_multiple_actions():
    earlier = datetime(2026, 11, 1, 9, 0, tzinfo=timezone.utc)
    later_still = datetime(2026, 11, 1, 20, 0, tzinfo=timezone.utc)
    actions = [
        CreateEvent(confidence=0.9, event=EventDetails(title="A", start=earlier, end=NOW)),
        CreateEvent(confidence=0.9, event=EventDetails(title="B", start=LATER, end=later_still)),
    ]
    assert _compute_focus_window(actions) == (earlier, later_still)


def test_compute_focus_window_ignores_delete_events_with_no_dates():
    assert _compute_focus_window([DeleteEvent(confidence=0.9, event_id="evt_1")]) is None


def test_compute_focus_window_uses_only_the_fields_set_on_an_update():
    action = UpdateEvent(confidence=0.9, event_id="evt_1", color_id="5")
    assert _compute_focus_window([action]) is None


def test_focus_window_label_is_none_for_no_window():
    assert _focus_window_label(None) is None


def test_focus_window_label_says_today_for_the_actual_current_day():
    now = datetime.now(timezone.utc)
    assert _focus_window_label((now, now + timedelta(hours=1))) == "today"


def test_focus_window_label_names_the_weekday_for_a_single_other_day():
    assert _focus_window_label((NOW, LATER)) == NOW.strftime("%A")


def test_focus_window_label_says_this_week_for_a_multi_day_span():
    assert _focus_window_label((NOW, NOW + timedelta(days=6))) == "this week"


def test_focus_window_label_names_the_month_for_a_wide_span():
    assert _focus_window_label((NOW, NOW + timedelta(days=60))) == NOW.strftime("%B")


@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.main._authenticate", new_callable=AsyncMock)
def test_voice_session_reports_calendar_api_errors_cleanly(mock_authenticate, mock_for_user):
    # A real Google API failure (e.g. Calendar API not enabled yet) must
    # become a clean {"type": "error"} message, not crash the connection.
    mock_authenticate.return_value = {"id": "user_1", "email": "a@example.com"}
    resp = SimpleNamespace(status=403, reason="Forbidden")
    content = b'{"error": {"message": "Calendar API has not been used in this project."}}'
    mock_for_user.side_effect = HttpError(resp, content)

    with TestClient(app).websocket_connect("/ws/voice") as ws:
        ws.send_json({"access_token": "good-token"})
        message = ws.receive_json()

    assert message["type"] == "error"
    assert "Calendar API has not been used" in message["message"]


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
async def test_resolve_command_applies_actions_and_returns_full_message(mock_parse):
    # The shared pipeline behind both /ws/voice and POST /commands/text —
    # a typed command should resolve exactly like a spoken one.
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Focus time", start=NOW, end=LATER))
    mock_parse.return_value = IntentResult(transcript="book focus time", actions=[action], reply="Booked it.")
    calendar = MagicMock()
    calendar.apply.return_value = {"undo": {"type": "delete_event", "event_id": "evt_new"}}

    message = await _resolve_command(
        "book focus time", calendar, {"events": []}, set(), "UTC", [], None, speak_replies=False
    )

    assert message["transcript"] == "book focus time"
    assert message["reply"] == "Booked it."
    assert message["actions"][0]["status"] == "applied"
    assert message["focus_window"] == {"start": NOW.isoformat(), "end": LATER.isoformat()}
    assert "speech_audio_base64" not in message


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
async def test_resolve_command_streams_status_updates_when_given_a_callback(mock_parse):
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Focus time", start=NOW, end=LATER))
    mock_parse.return_value = IntentResult(transcript="book focus time", actions=[action], reply="Booked it.")
    calendar = MagicMock()
    calendar.apply.return_value = {"undo": {"type": "delete_event", "event_id": "evt_new"}}
    seen: list[str] = []

    async def on_status(message: str) -> None:
        seen.append(message)

    await _resolve_command(
        "book focus time", calendar, {"events": []}, set(), "UTC", [], None,
        speak_replies=False, on_status=on_status,
    )

    assert "Checking your calendar…" in seen
    assert "Updating your calendar…" in seen
    assert "Responding…" in seen


@patch("app.main._synthesize_safely", new_callable=AsyncMock)
@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
async def test_resolve_command_attaches_speech_audio_when_requested_and_enabled(mock_parse, mock_synthesize):
    mock_parse.return_value = IntentResult(transcript="what's today", actions=[], reply="Nothing scheduled.")
    mock_synthesize.return_value = b"audio-bytes"

    with patch.object(settings, "tts_enabled", True):
        message = await _resolve_command(
            "what's today", MagicMock(), {"events": []}, set(), "UTC", [], None, speak_replies=True
        )

    assert message["speech_audio_base64"] is not None


@patch("app.main._synthesize_safely", new_callable=AsyncMock)
@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
async def test_resolve_command_never_synthesizes_while_tts_is_off_even_if_asked(mock_parse, mock_synthesize):
    mock_parse.return_value = IntentResult(transcript="what's today", actions=[], reply="Nothing scheduled.")

    with patch.object(settings, "tts_enabled", False):
        message = await _resolve_command(
            "what's today", MagicMock(), {"events": []}, set(), "UTC", [], None, speak_replies=True
        )

    assert "speech_audio_base64" not in message
    mock_synthesize.assert_not_called()


def test_final_reply_never_lets_the_model_narrate_a_write_that_is_still_pending():
    # The model writes its reply believing its actions will be applied, so
    # on a conflict it will claim a booking that never happened while the
    # event sits unconfirmed and uncreated. Regression: the reply said
    # "I've put Pizza Party on for 7 anyway" for an event that did not exist.
    results = [
        {
            "status": "needs_confirmation",
            "reason": "That overlaps “Shift” (6:00 PM–10:00 PM), already on your calendar.",
        }
    ]
    reply = _final_reply("Heads up, but I've put Pizza Party on for 7 anyway.", results)
    assert "Pizza Party" not in reply
    assert "Shift" in reply


def test_final_reply_prefers_a_real_failure_over_a_pending_one():
    results = [
        {"status": "needs_confirmation", "reason": "That overlaps something."},
        {"status": "failed", "reason": "Google Calendar error: quota exceeded."},
    ]
    assert _final_reply("Done!", results) == "Google Calendar error: quota exceeded."


def test_final_reply_still_trusts_the_model_when_everything_applied():
    results = [{"status": "applied"}]
    assert _final_reply("Booked it for 7.", results) == "Booked it for 7."


def _calendar_event(event_id, start, end, summary="Shift"):
    return {
        "id": event_id,
        "summary": summary,
        "start": {"dateTime": start.isoformat()},
        "end": {"dateTime": end.isoformat()},
    }


async def test_a_conflict_offers_other_times_instead_of_only_saying_no():
    # Saying "that's taken" is half an answer; the client renders these as
    # a tappable picker off the same candidate_slots field free-time uses.
    # Pinned: built off the real clock this test failed at some hours of the day.
    from app import clock

    morning = datetime(2026, 11, 16, 16, 0, tzinfo=timezone.utc)
    soon = morning + timedelta(hours=1)
    shift = _calendar_event("shift", soon, soon + timedelta(hours=2))
    action = CreateEvent(
        confidence=0.95,
        event=EventDetails(title="Pizza Party", start=soon, end=soon + timedelta(hours=1)),
    )
    validated = [
        ValidatedAction(
            action=action, status=ValidationStatus.NEEDS_CONFIRMATION, reason="That overlaps “Shift”."
        )
    ]

    with clock.frozen_at(morning):
        results = await _apply_validated(calendar=None, validated=validated, events=[shift])

    assert results[0]["status"] == "needs_confirmation"
    assert results[0].get("candidate_slots"), "a conflict should propose other times"
    shift_start, shift_end = soon, soon + timedelta(hours=2)
    for slot in results[0]["candidate_slots"]:
        start = datetime.fromisoformat(slot["start"])
        end = datetime.fromisoformat(slot["end"])
        assert start >= shift_end or end <= shift_start, "an alternative must avoid the clash"


async def test_a_repeating_conflict_does_not_propose_single_day_slots():
    # One day's openings would quietly suggest moving just one occurrence.
    soon = datetime.now(timezone.utc).replace(minute=0, second=0, microsecond=0) + timedelta(hours=1)
    shift = _calendar_event("shift", soon, soon + timedelta(hours=2))
    action = CreateEvent(
        confidence=0.95,
        event=EventDetails(
            title="Weekly sync",
            start=soon,
            end=soon + timedelta(hours=1),
            recurrence="RRULE:FREQ=WEEKLY;COUNT=4",
        ),
    )
    validated = [
        ValidatedAction(action=action, status=ValidationStatus.NEEDS_CONFIRMATION, reason="Clash.")
    ]

    results = await _apply_validated(calendar=None, validated=validated, events=[shift])

    assert "candidate_slots" not in results[0]


@patch("app.main.DeepgramTranscriber")
@patch("app.main.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.main._authenticate", new_callable=AsyncMock)
def test_voice_session_is_refused_before_any_audio_is_transcribed(
    mock_authenticate, mock_for_user, mock_fetch_context, mock_transcriber, monkeypatch
):
    from app import rate_limit

    monkeypatch.setattr(rate_limit, "voice_limiter", rate_limit.RateLimiter(rate_limit.Quota(0, timedelta(days=1))))
    mock_authenticate.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.return_value = MagicMock()
    mock_fetch_context.return_value = ({"events": []}, set())

    with TestClient(app).websocket_connect("/ws/voice") as ws:
        ws.send_json({"access_token": "good-token"})
        message = ws.receive_json()

    assert message["type"] == "error"
    assert message["code"] == "rate_limited"
    assert message["retry_after_seconds"] > 0
    assert "Typing still works" in message["message"]
    mock_transcriber.assert_not_called()


# --- session limits: handshake, audio cap, hang-ups --------------------------


class _FakeSocket:
    """Just enough of a WebSocket for _transcribe: a scripted stream of messages."""

    def __init__(self, messages):
        self._messages = list(messages)
        self.sent = []
        self.reads = 0

    async def receive(self):
        self.reads += 1
        return self._messages.pop(0)

    async def send_json(self, payload):
        self.sent.append(payload)


class _EchoTranscriber:
    """Drains the audio like Deepgram would and reports how many bytes arrived."""

    last_total = None

    async def stream(self, audio_chunks, on_transcript):
        total = 0
        async for chunk in audio_chunks:
            total += len(chunk)
        _EchoTranscriber.last_total = total
        await on_transcript("hello there", True)


@patch("app.main.DeepgramTranscriber", _EchoTranscriber)
async def test_transcribe_stops_reading_audio_at_the_cap(monkeypatch):
    from app.main import _AUDIO_BYTES_PER_SECOND, _transcribe

    monkeypatch.setattr(settings, "voice_max_seconds", 1)
    chunk = b"\0" * (_AUDIO_BYTES_PER_SECOND // 4)
    socket = _FakeSocket([{"bytes": chunk}] * 50)

    transcript = await _transcribe(socket)

    assert transcript == "hello there"
    assert _EchoTranscriber.last_total == _AUDIO_BYTES_PER_SECOND  # one second, not fifty chunks
    assert socket.reads == 4


@patch("app.main.DeepgramTranscriber", _EchoTranscriber)
async def test_transcribe_ends_at_the_end_sentinel():
    from app.main import _transcribe

    socket = _FakeSocket([{"bytes": b"\0" * 640}, {"text": "__end__"}])

    assert await _transcribe(socket) == "hello there"
    assert _EchoTranscriber.last_total == 640


class _SilentTranscriber:
    async def stream(self, audio_chunks, on_transcript):
        async for _ in audio_chunks:
            pass


@patch("app.main.DeepgramTranscriber", _SilentTranscriber)
async def test_transcribe_gives_up_on_a_client_that_never_finishes(monkeypatch):
    import asyncio

    from app import main

    monkeypatch.setattr(settings, "voice_max_seconds", 0)
    monkeypatch.setattr(main, "_AUDIO_GRACE_SECONDS", 0.05)

    class _Hanging:
        async def receive(self):
            await asyncio.sleep(10)

        async def send_json(self, payload):
            pass

    assert await main._transcribe(_Hanging()) == ""


def test_voice_session_times_out_a_socket_that_never_sends_its_handshake(monkeypatch):
    monkeypatch.setattr(settings, "voice_handshake_timeout_seconds", 0.05)

    with TestClient(app).websocket_connect("/ws/voice") as ws:
        message = ws.receive()

    assert message["type"] == "websocket.close"


@patch("app.main.DeepgramTranscriber", _EchoTranscriber)
async def test_transcribe_records_the_audio_it_took_on_the_usage():
    from app.main import _AUDIO_BYTES_PER_SECOND, _transcribe
    from app.usage import CommandUsage

    usage = CommandUsage("user_1", "voice")
    socket = _FakeSocket([{"bytes": b"\0" * (_AUDIO_BYTES_PER_SECOND * 2)}, {"text": "__end__"}])

    await _transcribe(socket, usage)

    assert usage.audio_seconds == 2.0


@patch("app.main.DeepgramTranscriber", _EchoTranscriber)
async def test_a_client_that_hangs_up_ends_the_session_instead_of_waiting():
    from starlette.websockets import WebSocketDisconnect

    from app.main import _transcribe

    socket = _FakeSocket([{"type": "websocket.disconnect", "code": 1005}])

    with pytest.raises(WebSocketDisconnect):
        await _transcribe(socket)


class _IdleTimeoutTranscriber:
    """Deepgram closing the stream because no audio arrived."""

    async def stream(self, audio_chunks, on_transcript):
        from websockets.exceptions import ConnectionClosedError
        from websockets.frames import Close

        raise ConnectionClosedError(Close(1011, "net0001"), None)


@patch("app.main.DeepgramTranscriber", _IdleTimeoutTranscriber)
async def test_deepgram_closing_an_idle_stream_means_nothing_was_said():
    from app.main import _transcribe

    assert await _transcribe(_FakeSocket([])) == ""


@patch("app.main._transcribe", new_callable=AsyncMock)
async def test_nothing_is_resolved_for_a_session_that_hung_up(mock_transcribe):
    from starlette.websockets import WebSocketDisconnect

    from app.main import _listen_and_answer
    from app.usage import CommandUsage

    mock_transcribe.side_effect = WebSocketDisconnect()
    with patch("app.main._resolve_command", new_callable=AsyncMock) as mock_resolve:
        await _listen_and_answer(
            MagicMock(), MagicMock(), {"events": []}, set(), "UTC", [], None, False, CommandUsage("u", "voice")
        )

    mock_resolve.assert_not_awaited()


@patch("app.main._listen_and_answer", new_callable=AsyncMock)
@patch("app.main.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.main._authenticate", new_callable=AsyncMock)
def test_a_session_that_took_no_audio_costs_the_user_nothing(
    mock_authenticate, mock_for_user, mock_fetch_context, mock_listen
):
    from app.rate_limit import command_limiter, voice_limiter

    mock_authenticate.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.return_value = MagicMock()
    mock_fetch_context.return_value = ({"events": []}, set())

    with TestClient(app).websocket_connect("/ws/voice") as ws:
        ws.send_json({"access_token": "good-token"})

    assert voice_limiter._hits == {}
    assert command_limiter._hits == {}


@patch("app.main._listen_and_answer", new_callable=AsyncMock)
@patch("app.main.fetch_calendar_context", new_callable=AsyncMock)
@patch("app.main.GoogleCalendarClient.for_user", new_callable=AsyncMock)
@patch("app.main._authenticate", new_callable=AsyncMock)
def test_a_session_that_took_audio_keeps_its_cost(mock_authenticate, mock_for_user, mock_fetch_context, mock_listen):
    from app.rate_limit import voice_limiter

    mock_authenticate.return_value = {"id": "user_1", "email": "a@example.com"}
    mock_for_user.return_value = MagicMock()
    mock_fetch_context.return_value = ({"events": []}, set())

    async def heard_something(*args):
        from app.usage import CommandUsage

        next(a for a in args if isinstance(a, CommandUsage)).audio_seconds = 3.0

    mock_listen.side_effect = heard_something

    with TestClient(app).websocket_connect("/ws/voice") as ws:
        ws.send_json({"access_token": "good-token"})

    assert len(voice_limiter._hits["user_1"]) == 1


def _unsure(reason="There are two 1:1s, and the user didn't say which."):
    return {"status": "needs_clarification", "reason": reason, "action": {"type": "update_event"}}


def test_an_unsure_request_shows_the_models_question_not_its_note_to_itself():
    # Regression: the pop-up read "…but the user has not said which time they'd
    # like" — ambiguity_reason, a note about the user, shown to the user.
    reply = "You've got two 1:1s with Sam. Which one should I move?"

    assert _final_reply(reply, [_unsure()]) == reply


def test_an_unsure_request_never_shows_the_models_claim_that_it_acted():
    # The model's reply may narrate the guess ("I'll move Thursday's"); with
    # nothing asked, fall back to the reason rather than claim a write.
    shown = _final_reply("Moved your Thursday 1:1 to Friday.", [_unsure("Which 1:1 did you mean?")])

    assert shown == "Which 1:1 did you mean?"


def test_a_clash_and_a_question_are_both_shown():
    clash = {"status": "needs_confirmation", "reason": "That overlaps “Class”.", "action": {"type": "create_event"}}

    shown = _final_reply("Which one did you mean?", [clash, _unsure()])

    assert "That overlaps “Class”." in shown
    assert "Which one did you mean?" in shown


def test_clarification_is_not_offered_for_confirmation_by_the_server():
    from app.validator import ValidationStatus

    assert ValidationStatus.NEEDS_CLARIFICATION.value != ValidationStatus.NEEDS_CONFIRMATION.value


def test_a_note_about_the_user_is_never_shown_to_the_user():
    # Regression: "The user wants the other Friday sessions moved to noon…" was
    # shown as the reply — the model's note to the server.
    note = "The user wants the other Friday sessions moved. Only the Dec 4 one is clearly a remaining occurrence."

    shown = _final_reply("Moving them now.", [_unsure(note)])

    assert "user" not in shown.lower()
    assert shown.endswith("?") or "?" in shown
