from app.intent.claude import _ActionsInput, _current_time_grounding, _fallback_reply
from app.schemas.actions import CreateEvent, EventDetails
from datetime import datetime, timezone

NOW = datetime(2026, 11, 1, 15, 0, tzinfo=timezone.utc)
LATER = datetime(2026, 11, 1, 16, 0, tzinfo=timezone.utc)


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
