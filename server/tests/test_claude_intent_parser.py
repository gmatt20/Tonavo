from unittest.mock import AsyncMock, MagicMock
from types import SimpleNamespace
from zoneinfo import ZoneInfo

from app.intent.calendar_view import CalendarView
from app.intent.claude import (
    ClaudeIntentParser,
    _ActionsInput,
    _current_time_grounding,
    _fallback_reply,
    _localize_action_times,
)
from app.schemas.actions import CreateEvent, DeleteEvent, EventDetails, FindFreeTime, QuerySchedule, UpdateEvent
from datetime import datetime, timezone

NOW = datetime(2026, 11, 1, 15, 0, tzinfo=timezone.utc)
LATER = datetime(2026, 11, 1, 16, 0, tzinfo=timezone.utc)
# Deliberately naive — no tzinfo — standing in for a timestamp the model
# resolved into local time but didn't suffix with a UTC offset.
NAIVE_START = datetime(2026, 11, 7, 18, 0)
NAIVE_END = datetime(2026, 11, 7, 22, 0)


def test_actions_input_parses_without_a_reply():
    """Regression test: a forced tool call that omits "reply" must not crash
    the whole session — it used to, because the field was required with no
    default, raising a pydantic ValidationError straight out of parse().
    """
    parsed = _ActionsInput.model_validate(
        {
            "actions": [
                {
                    "type": "create_event",
                    "confidence": 0.9,
                    "event": {"title": "Coffee", "start": NOW.isoformat(), "end": LATER.isoformat()},
                }
            ]
        }
    )
    assert parsed.reply == ""
    assert len(parsed.actions) == 1


def test_fallback_reply_for_no_actions():
    assert _fallback_reply([]) == "I didn't catch anything to act on there."


def test_fallback_reply_for_one_action():
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Coffee", start=NOW, end=LATER))
    assert _fallback_reply([action]) == "On it."


def test_fallback_reply_for_multiple_actions():
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Coffee", start=NOW, end=LATER))
    assert _fallback_reply([action, action]) == "On it — 2 things."


def test_current_time_grounding_spells_out_the_weekday_in_the_given_zone():
    # A moment deliberately near a UTC day boundary, where naive UTC-only
    # grounding would hand the model the wrong weekday entirely — this is
    # exactly the bug this grounding exists to prevent.
    grounding = _current_time_grounding("America/Los_Angeles")
    assert grounding.split(",")[0] in (
        "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"
    )
    assert "PST" in grounding or "PDT" in grounding


def test_current_time_grounding_falls_back_to_utc_for_an_unrecognized_zone():
    grounding = _current_time_grounding("Not/A/Real/Zone")
    assert "UTC" in grounding


async def test_prompt_includes_the_displayed_calendar_view_when_given():
    parser = ClaudeIntentParser()
    parser._client = MagicMock()
    parser._client.messages.create = AsyncMock(return_value=SimpleNamespace(content=[SimpleNamespace(
        type="tool_use", input={"actions": [], "reply": "Nothing Wednesday."},
    )]))
    view = CalendarView(mode="week", window_start=NOW, window_end=NOW.replace(day=8))

    await parser.parse("What's on Wednesday?", {"events": []}, "UTC", calendar_view=view)

    content = parser._client.messages.create.call_args.kwargs["messages"][0]["content"]
    assert "Currently displayed on screen: week view" in content
    assert "2026-11-01T15:00:00+00:00 to 2026-11-08T15:00:00+00:00" in content


async def test_prompt_omits_the_calendar_view_line_when_not_given():
    parser = ClaudeIntentParser()
    parser._client = MagicMock()
    parser._client.messages.create = AsyncMock(return_value=SimpleNamespace(content=[SimpleNamespace(
        type="tool_use", input={"actions": [], "reply": "On it."},
    )]))

    await parser.parse("Book coffee", {"events": []}, "UTC")

    content = parser._client.messages.create.call_args.kwargs["messages"][0]["content"]
    assert "Currently displayed on screen" not in content


def test_localize_action_times_attaches_the_user_zone_to_a_naive_datetime():
    # Regression test: a naive start/end (the model resolved local time but
    # didn't suffix a UTC offset) must not reach Google's API that way —
    # that's exactly what produced "Missing time zone definition for start
    # time" in production.
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Shift", start=NAIVE_START, end=NAIVE_END))

    _localize_action_times([action], "America/Los_Angeles")

    assert action.event.start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert action.event.start.replace(tzinfo=None) == NAIVE_START
    assert action.event.end.tzinfo == ZoneInfo("America/Los_Angeles")


def test_localize_action_times_converts_an_aware_datetime_without_shifting_the_instant():
    # An already-aware value (the model did include a numeric offset) gets
    # re-expressed under the named zone rather than left as a bare fixed
    # offset — so later code can read a real IANA name off it. The real
    # instant in time must not move.
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Shift", start=NOW, end=LATER))

    _localize_action_times([action], "America/Los_Angeles")

    assert action.event.start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert action.event.start == NOW  # same instant, not shifted


def test_localize_action_times_falls_back_to_utc_for_an_unrecognized_zone():
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Shift", start=NAIVE_START, end=NAIVE_END))

    _localize_action_times([action], "Not/A/Real/Zone")

    assert action.event.start.tzinfo == ZoneInfo("UTC")


def test_localize_action_times_covers_every_action_type_that_carries_a_datetime():
    update = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NAIVE_START, new_end=NAIVE_END)
    free_time = FindFreeTime(confidence=0.9, window_start=NAIVE_START, window_end=NAIVE_END, duration_minutes=30)
    query = QuerySchedule(confidence=0.9, window_start=NAIVE_START, window_end=NAIVE_END)
    delete = DeleteEvent(confidence=0.9, event_id="evt_2")

    # Must not crash on delete_event, which carries no datetime fields.
    _localize_action_times([update, free_time, query, delete], "America/Los_Angeles")

    assert update.new_start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert update.new_end.tzinfo == ZoneInfo("America/Los_Angeles")
    assert free_time.window_start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert free_time.window_end.tzinfo == ZoneInfo("America/Los_Angeles")
    assert query.window_start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert query.window_end.tzinfo == ZoneInfo("America/Los_Angeles")


async def test_parse_localizes_naive_timestamps_from_the_model_before_returning():
    # End-to-end: parse() must apply the localization step itself, not just
    # expose it as a helper nothing calls.
    parser = ClaudeIntentParser()
    parser._client = MagicMock()
    parser._client.messages.create = AsyncMock(return_value=SimpleNamespace(content=[SimpleNamespace(
        type="tool_use",
        input={
            "actions": [{
                "type": "create_event", "confidence": 0.9,
                "event": {"title": "Shift", "start": "2026-11-07T18:00:00", "end": "2026-11-07T22:00:00"},
            }],
            "reply": "Booked it.",
        },
    )]))

    result = await parser.parse("Book my shift", {"events": []}, "America/Los_Angeles")

    assert result.actions[0].event.start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert result.actions[0].event.end.tzinfo == ZoneInfo("America/Los_Angeles")
