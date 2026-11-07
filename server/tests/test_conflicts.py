"""Conflict detection is about catching a real double-booking the user
would not otherwise notice — not about flagging every overlap. These pin
both halves: what counts, and what deliberately does not.
"""

from datetime import datetime, timedelta, timezone

from app.calendar.conflicts import describe_clashes, overlapping_events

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
