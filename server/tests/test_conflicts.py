"""Conflict detection is about catching a real double-booking the user
would not otherwise notice — not about flagging every overlap. These pin
both halves: what counts, and what deliberately does not.
"""

from datetime import datetime, timedelta, timezone

from app.calendar.conflicts import (
    MAX_OCCURRENCES,
    describe_clashes,
    expand_occurrences,
    is_negotiable,
    overlapping_events,
)

BASE = datetime(2026, 11, 7, 15, 0, tzinfo=timezone.utc)


def _event(event_id, start, end, *, summary="Dentist", **extra):
    return {
        "id": event_id,
        "summary": summary,
        "start": {"dateTime": start.isoformat()},
        "end": {"dateTime": end.isoformat()},
        **extra,
    }


def _all_day(event_id, date, summary="Vacation"):
    return {
        "id": event_id,
        "summary": summary,
        "start": {"date": date},
        "end": {"date": date},
    }


def test_an_overlapping_commitment_is_a_clash():
    existing = [_event("a", BASE, BASE + timedelta(hours=1))]
    clashes = overlapping_events(
        BASE + timedelta(minutes=30), BASE + timedelta(minutes=90), existing
    )
    assert [c["id"] for c in clashes] == ["a"]


def test_back_to_back_is_not_a_clash():
    # An event ending exactly when the next starts is normal scheduling.
    existing = [_event("a", BASE, BASE + timedelta(hours=1))]
    clashes = overlapping_events(
        BASE + timedelta(hours=1), BASE + timedelta(hours=2), existing
    )
    assert clashes == []


def test_an_all_day_event_does_not_block_a_timed_one():
    existing = [_all_day("a", "2026-11-07")]
    clashes = overlapping_events(BASE, BASE + timedelta(hours=1), existing)
    assert clashes == []


def test_an_event_marked_free_is_not_a_commitment():
    existing = [_event("a", BASE, BASE + timedelta(hours=1), transparency="transparent")]
    clashes = overlapping_events(BASE, BASE + timedelta(hours=1), existing)
    assert clashes == []


def test_a_declined_invitation_is_not_a_commitment():
    existing = [
        _event(
            "a",
            BASE,
            BASE + timedelta(hours=1),
            attendees=[{"self": True, "responseStatus": "declined"}],
        )
    ]
    clashes = overlapping_events(BASE, BASE + timedelta(hours=1), existing)
    assert clashes == []


def test_someone_else_declining_still_leaves_it_a_commitment():
    existing = [
        _event(
            "a",
            BASE,
            BASE + timedelta(hours=1),
            attendees=[{"email": "them@example.com", "responseStatus": "declined"}],
        )
    ]
    clashes = overlapping_events(BASE, BASE + timedelta(hours=1), existing)
    assert [c["id"] for c in clashes] == ["a"]


def test_the_event_being_moved_never_clashes_with_its_own_old_slot():
    existing = [_event("a", BASE, BASE + timedelta(hours=1))]
    clashes = overlapping_events(
        BASE, BASE + timedelta(hours=1), existing, ignoring_event_id="a"
    )
    assert clashes == []


def test_the_reason_names_what_the_user_is_already_committed_to():
    existing = [_event("a", BASE, BASE + timedelta(hours=1), summary="Dentist")]
    reason = describe_clashes(existing)
    assert "Dentist" in reason


def test_the_reason_counts_the_remaining_clashes():
    existing = [
        _event("a", BASE, BASE + timedelta(hours=1), summary="Dentist"),
        _event("b", BASE, BASE + timedelta(hours=1), summary="Standup"),
    ]
    reason = describe_clashes(existing)
    assert "Dentist" in reason and "1 other event" in reason


# --- Recurring expansion --------------------------------------------------


def test_a_plain_event_expands_to_just_itself():
    occurrences = expand_occurrences(
        BASE, BASE + timedelta(hours=1), None, through=BASE + timedelta(days=90)
    )
    assert occurrences == [(BASE, BASE + timedelta(hours=1))]


def test_every_occurrence_carries_the_first_instances_duration():
    occurrences = expand_occurrences(
        BASE,
        BASE + timedelta(hours=4),
        "RRULE:FREQ=WEEKLY;COUNT=3",
        through=BASE + timedelta(days=90),
    )
    assert len(occurrences) == 3
    assert all(end - start == timedelta(hours=4) for start, end in occurrences)


def test_expansion_stops_at_the_horizon():
    # Nothing past the fetched window to compare against, so don't expand there.
    occurrences = expand_occurrences(
        BASE, BASE + timedelta(hours=1), "RRULE:FREQ=DAILY", through=BASE + timedelta(days=3)
    )
    assert len(occurrences) == 4  # today plus three more


def test_an_endless_rule_is_bounded_rather_than_hanging():
    occurrences = expand_occurrences(
        BASE, BASE + timedelta(hours=1), "RRULE:FREQ=HOURLY", through=BASE + timedelta(days=3650)
    )
    assert len(occurrences) == MAX_OCCURRENCES


def test_an_unparseable_rule_falls_back_to_the_single_instance():
    # Model-generated: a malformed rule should cost coverage, not the command.
    occurrences = expand_occurrences(
        BASE, BASE + timedelta(hours=1), "RRULE:FREQ=NONSENSE", through=BASE + timedelta(days=30)
    )
    assert occurrences == [(BASE, BASE + timedelta(hours=1))]


def test_a_repeating_clash_names_the_days_not_a_count():
    # Regression: "2 occurrences clash" counted weeks inside an invisible
    # look-ahead window, so a user who could see one Class on screen was told
    # about two.
    tuesday = BASE + timedelta(days=(1 - BASE.weekday()) % 7)
    existing = [
        _event("a", tuesday, tuesday + timedelta(hours=3), summary="Class"),
        _event("b", tuesday + timedelta(days=7), tuesday + timedelta(days=7, hours=3), summary="Class"),
    ]

    reason = describe_clashes(existing, clashing_occurrences=2, recurring=True)

    assert "“Class”" in reason
    assert "on Tuesdays, starting" in reason
    assert "occurrences" not in reason
    assert " of " not in reason


def test_clashes_on_several_weekdays_are_listed_once_each():
    monday = BASE + timedelta(days=(0 - BASE.weekday()) % 7)
    existing = [
        _event("a", monday, monday + timedelta(hours=1), summary="Standup"),
        _event("b", monday + timedelta(days=2), monday + timedelta(days=2, hours=1), summary="Standup"),
        _event("c", monday + timedelta(days=7), monday + timedelta(days=7, hours=1), summary="Standup"),
    ]

    reason = describe_clashes(existing, clashing_occurrences=3, recurring=True)

    assert "on Mondays and Wednesdays, starting" in reason


def test_a_single_repeating_clash_names_its_day():
    existing = [_event("a", BASE, BASE + timedelta(hours=1), summary="Dentist")]

    reason = describe_clashes(existing, clashing_occurrences=1, recurring=True)

    assert reason.startswith("That clashes with “Dentist”")
    assert "starting" not in reason


# --- Fixed vs negotiable --------------------------------------------------


def test_a_solo_one_off_is_something_tonavo_can_offer_to_move():
    assert is_negotiable(_event("a", BASE, BASE + timedelta(hours=1)))


def test_an_event_with_other_people_on_it_stays_fixed():
    # Moving it is a social act, not a scheduling one.
    event = _event(
        "a", BASE, BASE + timedelta(hours=1),
        attendees=[{"self": True}, {"email": "them@example.com"}],
    )
    assert not is_negotiable(event)


def test_your_own_attendance_alone_does_not_make_it_fixed():
    event = _event("a", BASE, BASE + timedelta(hours=1), attendees=[{"self": True}])
    assert is_negotiable(event)


def test_an_occurrence_of_a_series_stays_fixed():
    # Moving one raises what to do about the rest; don't offer casually.
    event = _event("a", BASE, BASE + timedelta(hours=1), recurringEventId="series_1")
    assert not is_negotiable(event)


def test_the_reason_offers_to_move_a_block_the_user_set_for_themselves():
    solo = [_event("a", BASE, BASE + timedelta(hours=1), summary="Focus time")]
    assert "move that instead" in describe_clashes(solo)


def test_the_reason_does_not_offer_to_move_someone_elses_meeting():
    shared = [
        _event(
            "a", BASE, BASE + timedelta(hours=1), summary="Standup",
            attendees=[{"email": "them@example.com"}],
        )
    ]
    assert "move that instead" not in describe_clashes(shared)
