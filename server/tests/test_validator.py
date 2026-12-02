from datetime import datetime, timedelta, timezone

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


def test_an_ambiguous_reference_is_a_question_not_something_to_confirm():
    # Regression: an ambiguous action used to be held as "needs confirmation",
    # so the pop-up offered a Confirm button on what was really a question —
    # and confirming it booked the model's guess as a brand new event.
    action = CreateEvent(
        confidence=0.4,
        event=_event("Lunch"),
        ambiguous=True,
        ambiguity_reason="Two events match 'my 3pm'.",
    )
    result = ActionValidator().validate(action, existing_event_ids=set())
    assert result.status == ValidationStatus.NEEDS_CLARIFICATION
    assert "my 3pm" in result.reason


def test_an_ambiguous_action_with_no_reason_still_asks_something_sensible():
    action = CreateEvent(confidence=0.4, event=_event("Lunch"), ambiguous=True)

    result = ActionValidator().validate(action, existing_event_ids=set())

    assert result.status == ValidationStatus.NEEDS_CLARIFICATION
    assert result.reason and "the user" not in result.reason.lower()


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


def test_update_resolves_the_owning_calendar_from_the_event_list():
    # A move on a shared calendar must carry that calendar's id forward, so
    # the eventual write (and its undo) target the right calendar — not
    # primary, where the event isn't.
    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW, new_end=LATER)
    result = ActionValidator().validate(
        action,
        existing_event_ids={"evt_1"},
        events=[{**_existing("evt_1"), "calendarId": "work@example.com"}],
    )
    assert result.status == ValidationStatus.OK
    assert action.calendar_id == "work@example.com"


def test_delete_resolves_the_owning_calendar_too():
    action = DeleteEvent(confidence=0.9, event_id="evt_1")
    result = ActionValidator().validate(
        action,
        existing_event_ids={"evt_1"},
        events=[{**_existing("evt_1"), "calendarId": "work@example.com"}],
    )
    assert result.status == ValidationStatus.NEEDS_CONFIRMATION
    assert action.calendar_id == "work@example.com"


def test_series_update_resolves_an_occurrence_to_its_master():
    action = UpdateEvent(
        confidence=0.9, event_id="evt_standup_mon", scope="series",
        new_start=NOW,
        new_end=LATER,
    )
    occurrences = [
        {**_existing("evt_standup_mon", start=EVEN_LATER, end=EVEN_LATER_END),
         "recurringEventId": "series_standup", "calendarId": "work@example.com"},
        {**_existing("evt_standup_wed", start=EVEN_LATER, end=EVEN_LATER_END),
         "recurringEventId": "series_standup", "calendarId": "work@example.com"},
    ]
    result = ActionValidator().validate(
        action,
        existing_event_ids={"evt_standup_mon", "evt_standup_wed", "series_standup"},
        events=occurrences,
    )
    assert result.status == ValidationStatus.OK
    assert action.event_id == "series_standup"
    assert action.calendar_id == "work@example.com"


def test_series_update_of_a_non_repeating_event_is_rejected():
    action = UpdateEvent(confidence=0.9, event_id="evt_solo", scope="series", new_start=NOW, new_end=LATER)
    result = ActionValidator().validate(
        action, existing_event_ids={"evt_solo"}, events=[_existing("evt_solo")]
    )
    assert result.status == ValidationStatus.REJECTED
    assert "series" in result.reason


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


# --- Recurring conflict detection -----------------------------------------


def _recurring(title="Shift", recurrence="RRULE:FREQ=WEEKLY;COUNT=4") -> EventDetails:
    return EventDetails(title=title, start=NOW, end=LATER, recurrence=recurrence)


def test_a_clash_on_a_later_occurrence_is_caught_not_just_the_first():
    # The real case: weekend shifts are fine this week and collide in three
    # weeks. Checking only the first instance would miss it entirely.
    third_week = NOW + timedelta(weeks=2)
    action = CreateEvent(confidence=0.95, event=_recurring())
    result = ActionValidator().validate(
        action,
        existing_event_ids={"evt_1"},
        events=[_existing("evt_1", start=third_week, end=third_week + timedelta(hours=1))],
    )
    assert result.status == ValidationStatus.NEEDS_CONFIRMATION


def test_the_reason_names_the_clash_without_counting_occurrences():
    third_week = NOW + timedelta(weeks=2)
    action = CreateEvent(confidence=0.95, event=_recurring())
    result = ActionValidator().validate(
        action,
        existing_event_ids={"evt_1"},
        events=[_existing("evt_1", start=third_week, end=third_week + timedelta(hours=1))],
    )
    assert result.reason.startswith("That clashes with")
    # Never claims a total: occurrences past the last fetched event are
    # not checked, so a count would be asserting more than we know.
    assert "occurrence" not in result.reason
    assert " of " not in result.reason


def test_a_recurring_series_clear_of_everything_stays_ok():
    far_off = NOW + timedelta(weeks=2, hours=6)
    action = CreateEvent(confidence=0.95, event=_recurring())
    result = ActionValidator().validate(
        action,
        existing_event_ids={"evt_1"},
        events=[_existing("evt_1", start=far_off, end=far_off + timedelta(hours=1))],
    )
    assert result.status == ValidationStatus.OK
