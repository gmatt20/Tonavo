from datetime import datetime, timezone

from app.schemas.actions import CreateEvent, DeleteEvent, EventDetails, UpdateEvent
from app.validator import ActionValidator, ValidationStatus

NOW = datetime(2026, 11, 1, 15, 0, tzinfo=timezone.utc)
LATER = datetime(2026, 11, 1, 16, 0, tzinfo=timezone.utc)
EVEN_LATER = datetime(2026, 11, 1, 20, 0, tzinfo=timezone.utc)
EVEN_LATER_END = datetime(2026, 11, 1, 21, 0, tzinfo=timezone.utc)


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


# --- Conflict detection ---------------------------------------------------
#
# The validator owns the policy (a clash confirms rather than rejects, so the
# user stays in control); app/calendar/conflicts.py owns the interval math and
# is tested separately in test_conflicts.py.


def _existing(event_id: str, start=NOW, end=LATER, summary="Dentist") -> dict:
    return {
        "id": event_id,
        "summary": summary,
        "start": {"dateTime": start.isoformat()},
        "end": {"dateTime": end.isoformat()},
    }


def test_creating_over_an_existing_commitment_confirms_rather_than_rejects():
    action = CreateEvent(confidence=0.95, event=_event())
    result = ActionValidator().validate(
        action, existing_event_ids={"evt_1"}, events=[_existing("evt_1")]
    )
    assert result.status == ValidationStatus.NEEDS_CONFIRMATION
    assert "Dentist" in result.reason


def test_creating_in_free_time_stays_ok():
    free_slot_event = _existing("evt_1", start=EVEN_LATER, end=EVEN_LATER_END)
    action = CreateEvent(confidence=0.95, event=_event())
    result = ActionValidator().validate(
        action, existing_event_ids={"evt_1"}, events=[free_slot_event]
    )
    assert result.status == ValidationStatus.OK


def test_moving_an_event_does_not_clash_with_its_own_old_slot():
    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW, new_end=LATER)
    result = ActionValidator().validate(
        action, existing_event_ids={"evt_1"}, events=[_existing("evt_1")]
    )
    assert result.status == ValidationStatus.OK


def test_moving_an_event_onto_another_commitment_confirms():
    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW, new_end=LATER)
    result = ActionValidator().validate(
        action,
        existing_event_ids={"evt_1", "evt_2"},
        events=[_existing("evt_1", start=EVEN_LATER, end=EVEN_LATER_END), _existing("evt_2")],
    )
    assert result.status == ValidationStatus.NEEDS_CONFIRMATION
    assert "Dentist" in result.reason


def test_a_pure_recolor_occupies_no_time_and_never_clashes():
    action = UpdateEvent(confidence=0.9, event_id="evt_1", color_id="5")
    result = ActionValidator().validate(
        action, existing_event_ids={"evt_1"}, events=[_existing("evt_1")]
    )
    assert result.status == ValidationStatus.OK


def test_without_calendar_events_validation_behaves_as_before():
    # Callers that pass no events (confirm/undo paths) must not start
    # silently skipping conflict checks *and* must not break.
    action = CreateEvent(confidence=0.95, event=_event())
    assert ActionValidator().validate(action, existing_event_ids=set()).status == ValidationStatus.OK
