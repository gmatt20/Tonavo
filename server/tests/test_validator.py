from datetime import datetime, timezone

from app.schemas.actions import CreateEvent, DeleteEvent, EventDetails, UpdateEvent
from app.validator import ActionValidator, ValidationStatus

NOW = datetime(2026, 11, 1, 15, 0, tzinfo=timezone.utc)
LATER = datetime(2026, 11, 1, 16, 0, tzinfo=timezone.utc)


def _event(title: str = "Focus time") -> EventDetails:
    return EventDetails(title=title, start=NOW, end=LATER)


def test_unambiguous_create_is_ok():
    action = CreateEvent(confidence=0.95, event=_event())
    result = ActionValidator().validate(action, existing_event_ids=set())
    assert result.status == ValidationStatus.OK


def test_ambiguous_reference_needs_confirmation():
    action = CreateEvent(
        confidence=0.4,
        event=_event("Lunch"),
        ambiguous=True,
        ambiguity_reason="Two events match 'my 3pm'.",
    )
    result = ActionValidator().validate(action, existing_event_ids=set())
    assert result.status == ValidationStatus.NEEDS_CONFIRMATION
    assert "my 3pm" in result.reason


def test_delete_is_always_destructive_and_confirms():
    action = DeleteEvent(confidence=0.9, event_id="evt_1")
    result = ActionValidator().validate(action, existing_event_ids={"evt_1"})
    assert result.status == ValidationStatus.NEEDS_CONFIRMATION


def test_update_unknown_event_is_rejected():
    action = UpdateEvent(confidence=0.9, event_id="evt_missing", new_start=NOW, new_end=LATER)
    result = ActionValidator().validate(action, existing_event_ids={"evt_1"})
    assert result.status == ValidationStatus.REJECTED


def test_update_known_event_is_ok():
    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW, new_end=LATER)
    result = ActionValidator().validate(action, existing_event_ids={"evt_1"})
    assert result.status == ValidationStatus.OK


def test_update_color_only_is_ok():
    action = UpdateEvent(confidence=0.9, event_id="evt_1", color_id="5")
    result = ActionValidator().validate(action, existing_event_ids={"evt_1"})
    assert result.status == ValidationStatus.OK


def test_validate_all_preserves_order():
    actions = [
        CreateEvent(confidence=0.9, event=_event("A")),
        DeleteEvent(confidence=0.9, event_id="evt_1"),
    ]
    results = ActionValidator().validate_all(actions, existing_event_ids={"evt_1"})
    assert [r.status for r in results] == [
        ValidationStatus.OK,
        ValidationStatus.NEEDS_CONFIRMATION,
    ]
