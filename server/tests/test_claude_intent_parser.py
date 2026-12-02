from unittest.mock import AsyncMock, MagicMock
from types import SimpleNamespace
from zoneinfo import ZoneInfo

from app.intent.calendar_view import CalendarView
from app.intent.claude import (
    ClaudeIntentParser,
    _ActionsInput,
    _SYSTEM_PROMPT,
    _TOOL,
    _current_time_grounding,
    _fallback_reply,
    localize_action_times,
    _trim_context,
)
from app.schemas.actions import (
    CreateEvent,
    DeleteEvent,
    EventDetails,
    FindFreeTime,
    PlanGoal,
    PlanWeek,
    PlanWindow,
    QuerySchedule,
    UpdateEvent,
)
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


def test_trim_context_keeps_only_what_the_model_needs():
    full = {
        "now": NOW.isoformat(),
        "events": [{
            "id": "evt_1",
            "summary": "1:1 with Sam",
            "start": {"dateTime": NOW.isoformat(), "timeZone": "UTC"},
            "end": {"dateTime": LATER.isoformat(), "timeZone": "UTC"},
            "recurrence": ["RRULE:FREQ=WEEKLY"],
            "recurringEventId": "series_1",
            "colorId": "3",
            "calendarId": "work@example.com",
            "calendarSummary": "Work",
            "location": "Room 2",
            "description": "A long description that must not reach the model",
            "attendees": [
                {"email": "a@b.com", "displayName": "Alex", "responseStatus": "accepted", "organizer": False},
                {"displayName": "No Email Guest"},
            ],
            "conferenceData": {"entryPoints": []},
            "htmlLink": "https://calendar.google.com/…",
            "etag": '"abc123"',
        }],
    }

    trimmed = _trim_context(full)

    event = trimmed["events"][0]
    assert event["id"] == "evt_1"
    assert event["summary"] == "1:1 with Sam"
    assert event["start"] == {"dateTime": NOW.isoformat()}
    assert event["end"] == {"dateTime": LATER.isoformat()}
    assert event["calendarId"] == "work@example.com"
    assert event["calendarSummary"] == "Work"
    assert event["location"] == "Room 2"
    assert event["recurrence"] == ["RRULE:FREQ=WEEKLY"]
    # Attendees are kept, but only the email + name the model needs to
    # recognise a guest — not response status, organizer flags, or an entry
    # with no email (Google can't invite one anyway).
    assert event["attendees"] == [{"email": "a@b.com", "displayName": "Alex"}]
    # The bulky, irrelevant fields are gone.
    for dropped in ("description", "conferenceData", "htmlLink", "etag"):
        assert dropped not in event
    # The timeZone on a boundary is dropped too — the model is handed the
    # zone separately and told never to do its own conversion.
    assert "timeZone" not in event["start"]


def test_trim_context_preserves_all_day_dates():
    context = {"events": [{"id": "e", "start": {"date": "2026-11-26"}, "end": {"date": "2026-11-27"}}]}

    event = _trim_context(context)["events"][0]

    assert event["start"] == {"date": "2026-11-26"}
    assert event["end"] == {"date": "2026-11-27"}


def test_trim_context_omits_now_when_the_input_has_none():
    assert "now" not in _trim_context({"events": []})


async def test_parse_caches_the_system_prompt_and_tool_schema():
    parser = ClaudeIntentParser()
    parser._client = MagicMock()
    parser._client.messages.create = AsyncMock(return_value=SimpleNamespace(content=[SimpleNamespace(
        type="tool_use", input={"actions": [], "reply": "OK."},
    )]))

    await parser.parse("Book coffee", {"events": []}, "UTC")

    kwargs = parser._client.messages.create.call_args.kwargs
    assert isinstance(kwargs["system"], list)
    assert kwargs["system"][0]["cache_control"] == {"type": "ephemeral"}
    assert kwargs["system"][0]["text"] == _SYSTEM_PROMPT
    assert kwargs["tools"][0]["cache_control"] == {"type": "ephemeral"}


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


def testlocalize_action_times_attaches_the_user_zone_to_a_naive_datetime():
    # Regression test: a naive start/end (the model resolved local time but
    # didn't suffix a UTC offset) must not reach Google's API that way —
    # that's exactly what produced "Missing time zone definition for start
    # time" in production.
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Shift", start=NAIVE_START, end=NAIVE_END))

    localize_action_times([action], "America/Los_Angeles")

    assert action.event.start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert action.event.start.replace(tzinfo=None) == NAIVE_START
    assert action.event.end.tzinfo == ZoneInfo("America/Los_Angeles")


def testlocalize_action_times_converts_an_aware_datetime_without_shifting_the_instant():
    # An already-aware value (the model did include a numeric offset) gets
    # re-expressed under the named zone rather than left as a bare fixed
    # offset — so later code can read a real IANA name off it. The real
    # instant in time must not move.
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Shift", start=NOW, end=LATER))

    localize_action_times([action], "America/Los_Angeles")

    assert action.event.start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert action.event.start == NOW  # same instant, not shifted


def testlocalize_action_times_falls_back_to_utc_for_an_unrecognized_zone():
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Shift", start=NAIVE_START, end=NAIVE_END))

    localize_action_times([action], "Not/A/Real/Zone")

    assert action.event.start.tzinfo == ZoneInfo("UTC")


def testlocalize_action_times_covers_every_action_type_that_carries_a_datetime():
    update = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NAIVE_START, new_end=NAIVE_END)
    free_time = FindFreeTime(confidence=0.9, window_start=NAIVE_START, window_end=NAIVE_END, duration_minutes=30)
    query = QuerySchedule(confidence=0.9, window_start=NAIVE_START, window_end=NAIVE_END)
    delete = DeleteEvent(confidence=0.9, event_id="evt_2")

    # Must not crash on delete_event, which carries no datetime fields.
    localize_action_times([update, free_time, query, delete], "America/Los_Angeles")

    assert update.new_start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert update.new_end.tzinfo == ZoneInfo("America/Los_Angeles")
    assert free_time.window_start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert free_time.window_end.tzinfo == ZoneInfo("America/Los_Angeles")
    assert query.window_start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert query.window_end.tzinfo == ZoneInfo("America/Los_Angeles")


def testlocalize_action_times_covers_plan_week():
    plan = PlanWeek(
        confidence=0.9,
        window_start=NAIVE_START,
        window_end=NAIVE_END,
        goals=[PlanGoal(title="Gym", count=3)],
        keep_free=[PlanWindow(start=NAIVE_START, end=NAIVE_END)],
    )

    localize_action_times([plan], "America/Los_Angeles")

    assert plan.window_start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert plan.window_end.tzinfo == ZoneInfo("America/Los_Angeles")
    assert plan.keep_free[0].start.tzinfo == ZoneInfo("America/Los_Angeles")
    assert plan.keep_free[0].end.tzinfo == ZoneInfo("America/Los_Angeles")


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


# --- the model's own mistakes -------------------------------------------------

_GOOD = {"actions": [], "reply": "Nothing to do."}
# A real failure: a stray colon where a date and time should be separated.
_BAD_DATE = {
    "actions": [{
        "type": "create_event", "confidence": 0.9,
        "event": {"title": "Coffee", "start": "2026-11-19:16:00:00-08:00", "end": "2026-11-19T17:00:00-08:00"},
    }],
    "reply": "Booked.",
}


def _reply(tool_input, input_tokens=100):
    return SimpleNamespace(
        content=[SimpleNamespace(type="tool_use", input=tool_input)],
        usage=SimpleNamespace(input_tokens=input_tokens, output_tokens=10),
    )


def _parser_replying(*replies):
    parser = ClaudeIntentParser()
    parser._client = MagicMock()
    parser._client.messages.create = AsyncMock(side_effect=list(replies))
    return parser


async def test_an_unusable_reply_is_asked_for_again():
    parser = _parser_replying(_reply(_BAD_DATE), _reply(_GOOD))

    result = await parser.parse("Book coffee", {"events": []}, "UTC")

    assert result.reply == "Nothing to do."
    assert parser._client.messages.create.await_count == 2


async def test_a_good_reply_is_not_asked_for_twice():
    parser = _parser_replying(_reply(_GOOD))

    await parser.parse("Book coffee", {"events": []}, "UTC")

    assert parser._client.messages.create.await_count == 1


async def test_it_gives_up_after_the_second_unusable_reply():
    from pydantic import ValidationError
    import pytest

    parser = _parser_replying(_reply(_BAD_DATE), _reply(_BAD_DATE))

    with pytest.raises(ValidationError):
        await parser.parse("Book coffee", {"events": []}, "UTC")

    assert parser._client.messages.create.await_count == 2


async def test_a_retried_command_is_billed_for_both_attempts():
    parser = _parser_replying(_reply(_BAD_DATE, input_tokens=100), _reply(_GOOD, input_tokens=120))

    result = await parser.parse("Book coffee", {"events": []}, "UTC")

    assert result.usage["input_tokens"] == 220
    assert result.usage["output_tokens"] == 20


def test_the_model_can_ask_for_a_rename():
    # Regression: update_event had no title field, so "rename it" had no action
    # to express it — and the model said it had done it anyway.
    schema = str(_TOOL["input_schema"])
    assert "new_title" in schema


def test_picking_an_offered_time_is_a_move_not_a_new_event():
    flat = " ".join(_SYSTEM_PROMPT.split())
    assert "that is a move of that same event" in flat
    assert "not a new event" in flat
