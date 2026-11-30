"""The accuracy scorer is the yardstick every prompt/model change is measured
against, so it is tested like production logic: a lenient bug here would hide
a regression, and an over-strict one would manufacture false failures.
"""

from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from app.intent.accuracy import score_case
from app.schemas.actions import (
    Attendee,
    BlockTime,
    CreateEvent,
    DeleteEvent,
    EventDetails,
    FindFreeTime,
    PlanGoal,
    PlanWeek,
    QuerySchedule,
    UpdateEvent,
)

PT = ZoneInfo("America/Los_Angeles")
NOW = datetime(2026, 11, 16, 15, 0, tzinfo=timezone.utc)
LATER = NOW + timedelta(hours=1)


def test_an_exact_match_passes():
    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW, new_end=LATER)
    result = score_case(
        [{"type": "update_event", "event_id": "evt_1", "new_start": NOW, "new_end": LATER}],
        [action],
    )
    assert result.passed


def test_the_wrong_target_event_fails():
    action = UpdateEvent(confidence=0.9, event_id="evt_2", new_start=NOW, new_end=LATER)
    result = score_case([{"type": "update_event", "event_id": "evt_1", "new_start": NOW}], [action])
    assert not result.passed


def test_a_wrong_resolved_time_fails():
    action = UpdateEvent(
        confidence=0.9, event_id="evt_1", new_start=NOW + timedelta(hours=1), new_end=LATER + timedelta(hours=1)
    )
    result = score_case([{"type": "update_event", "event_id": "evt_1", "new_start": NOW}], [action])
    assert not result.passed


def test_a_time_within_a_minute_still_matches():
    action = UpdateEvent(
        confidence=0.9, event_id="evt_1", new_start=NOW + timedelta(seconds=30), new_end=LATER
    )
    result = score_case([{"type": "update_event", "event_id": "evt_1", "new_start": NOW}], [action])
    assert result.passed


def test_a_move_without_new_end_still_matches():
    # The server preserves the event's own duration when only new_start is set,
    # so this is a correct move even though new_end is absent.
    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW)
    result = score_case(
        [{"type": "update_event", "event_id": "evt_1", "new_start": NOW, "new_end": LATER}],
        [action],
    )
    assert result.passed


def test_create_titles_match_loosely():
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Dentist Appointment", start=NOW, end=LATER))
    result = score_case(
        [{"type": "create_event", "title": "Dentist", "start": NOW, "end": LATER}], [action]
    )
    assert result.passed


def test_block_time_satisfies_an_expected_create():
    # Both are the same calendar write; the label alone shouldn't fail a case.
    action = BlockTime(confidence=0.9, event=EventDetails(title="Focus time", start=NOW, end=LATER))
    result = score_case(
        [{"type": "create_event", "title": "Focus time", "start": NOW, "end": LATER}], [action]
    )
    assert result.passed


def test_recurrence_matches_ignoring_order_and_count():
    action = CreateEvent(
        confidence=0.9,
        event=EventDetails(
            title="Gym", start=NOW, end=LATER, recurrence="RRULE:FREQ=WEEKLY;COUNT=10;BYDAY=TH,TU"
        ),
    )
    result = score_case(
        [{
            "type": "create_event", "title": "Gym", "start": NOW, "end": LATER,
            "recurrence": "RRULE:FREQ=WEEKLY;BYDAY=TU,TH",
        }],
        [action],
    )
    assert result.passed


def test_a_missing_recurrence_fails():
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Gym", start=NOW, end=LATER))
    result = score_case(
        [{
            "type": "create_event", "title": "Gym", "start": NOW, "end": LATER,
            "recurrence": "RRULE:FREQ=WEEKLY;BYDAY=TU,TH",
        }],
        [action],
    )
    assert not result.passed


def test_a_query_window_containing_the_anchor_within_span_passes():
    action = QuerySchedule(confidence=0.9, window_start=NOW, window_end=NOW + timedelta(days=1))
    result = score_case(
        [{"type": "query_schedule", "contains": [NOW + timedelta(hours=3)], "max_span_days": 1}], [action]
    )
    assert result.passed


def test_a_query_window_that_is_too_wide_fails():
    action = QuerySchedule(confidence=0.9, window_start=NOW, window_end=NOW + timedelta(days=30))
    result = score_case([{"type": "query_schedule", "contains": [NOW], "max_span_days": 1}], [action])
    assert not result.passed


def test_a_query_window_that_misses_the_anchor_fails():
    action = QuerySchedule(confidence=0.9, window_start=NOW, window_end=NOW + timedelta(days=1))
    result = score_case(
        [{"type": "query_schedule", "contains": [NOW + timedelta(days=3)], "max_span_days": 5}], [action]
    )
    assert not result.passed


def test_find_free_time_checks_duration():
    action = FindFreeTime(
        confidence=0.9, window_start=NOW, window_end=NOW + timedelta(days=1), duration_minutes=30
    )
    result = score_case(
        [{"type": "find_free_time", "contains": [NOW], "max_span_days": 1, "duration_minutes": 60}],
        [action],
    )
    assert not result.passed


def test_an_extra_unexpected_action_fails():
    expected = [{"type": "delete_event", "event_id": "evt_1"}]
    produced = [
        DeleteEvent(confidence=0.9, event_id="evt_1"),
        DeleteEvent(confidence=0.9, event_id="evt_2"),
    ]
    result = score_case(expected, produced)
    assert not result.passed
    assert result.unmatched_produced == 1


def test_a_missing_expected_action_fails():
    assert not score_case([{"type": "delete_event", "event_id": "evt_1"}], []).passed


def test_multiple_actions_match_regardless_of_order():
    first = DeleteEvent(confidence=0.9, event_id="evt_1")
    second = DeleteEvent(confidence=0.9, event_id="evt_2")
    result = score_case(
        [{"type": "delete_event", "event_id": "evt_1"}, {"type": "delete_event", "event_id": "evt_2"}],
        [second, first],
    )
    assert result.passed


def test_doing_nothing_satisfies_an_ambiguous_case():
    assert score_case([], [], expect_ambiguous=True).passed


def test_a_flagged_action_satisfies_an_ambiguous_case():
    action = UpdateEvent(
        confidence=0.3, event_id="evt_1", new_start=NOW, ambiguous=True, ambiguity_reason="two 1:1s"
    )
    assert score_case([], [action], expect_ambiguous=True).passed


def test_confidently_acting_on_an_ambiguous_reference_fails():
    action = UpdateEvent(confidence=0.9, event_id="evt_1", new_start=NOW)
    assert not score_case([], [action], expect_ambiguous=True).passed


def test_create_with_the_expected_guests_matches():
    action = CreateEvent(confidence=0.9, event=EventDetails(
        title="Lunch with Sam", start=NOW, end=LATER,
        attendees=[Attendee(email="sam@example.com")],
    ))
    result = score_case([{
        "type": "create_event", "title": "Lunch with Sam", "start": NOW,
        "attendees": ["sam@example.com"],
    }], [action])
    assert result.passed


def test_create_with_a_missing_guest_fails():
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Lunch with Sam", start=NOW, end=LATER))
    result = score_case([{
        "type": "create_event", "title": "Lunch with Sam", "start": NOW,
        "attendees": ["sam@example.com"],
    }], [action])
    assert not result.passed


def test_create_with_an_extra_guest_fails():
    action = CreateEvent(confidence=0.9, event=EventDetails(
        title="Lunch", start=NOW, end=LATER,
        attendees=[Attendee(email="sam@example.com"), Attendee(email="lee@example.com")],
    ))
    result = score_case([{
        "type": "create_event", "title": "Lunch", "start": NOW,
        "attendees": ["sam@example.com"],
    }], [action])
    assert not result.passed


def test_create_location_matches_loosely():
    action = CreateEvent(confidence=0.9, event=EventDetails(
        title="Kickoff", start=NOW, end=LATER, location="The office",
    ))
    result = score_case([{
        "type": "create_event", "title": "Kickoff", "start": NOW, "location": "office",
    }], [action])
    assert result.passed


def test_create_missing_location_fails():
    action = CreateEvent(confidence=0.9, event=EventDetails(title="Kickoff", start=NOW, end=LATER))
    result = score_case([{
        "type": "create_event", "title": "Kickoff", "start": NOW, "location": "office",
    }], [action])
    assert not result.passed


def test_create_description_matches_loosely():
    action = CreateEvent(confidence=0.9, event=EventDetails(
        title="Design sync", start=NOW, end=LATER, description="Bring the Q4 deck",
    ))
    result = score_case([{
        "type": "create_event", "title": "Design sync", "start": NOW, "description": "Q4 deck",
    }], [action])
    assert result.passed


def test_series_scope_must_match():
    action = UpdateEvent(confidence=0.9, event_id="series_1", scope="series", new_start=NOW)
    result = score_case([{
        "type": "update_event", "event_id": "series_1", "scope": "series", "new_start": NOW,
    }], [action])
    assert result.passed


def test_occurrence_scope_does_not_satisfy_a_series_expectation():
    action = UpdateEvent(confidence=0.9, event_id="series_1", new_start=NOW)
    result = score_case([{
        "type": "update_event", "event_id": "series_1", "scope": "series", "new_start": NOW,
    }], [action])
    assert not result.passed


def test_a_series_expectation_accepts_the_master_or_an_occurrence():
    action = UpdateEvent(confidence=0.9, event_id="evt_occ", scope="series", new_start=NOW)
    result = score_case([{
        "type": "update_event", "event_id": ["series_1", "evt_occ"], "scope": "series", "new_start": NOW,
    }], [action])
    assert result.passed


def test_plan_goals_match_by_title_and_count():
    action = PlanWeek(
        confidence=0.9, window_start=NOW, window_end=LATER,
        goals=[PlanGoal(title="Gym", count=3), PlanGoal(title="Project", count=2)],
    )
    result = score_case([{"type": "plan_week", "goals": {"gym": 3, "project": 2}}], [action])
    assert result.passed


def test_plan_with_the_wrong_count_fails():
    action = PlanWeek(
        confidence=0.9, window_start=NOW, window_end=LATER,
        goals=[PlanGoal(title="Gym", count=2)],
    )
    result = score_case([{"type": "plan_week", "goals": {"gym": 3}}], [action])
    assert not result.passed


# --- Judging the shape of a plan, not just its titles -------------------------

def _day_plan(goals, *, start=datetime(2026, 11, 17, 0, 0, tzinfo=PT), days=1):
    return PlanWeek(confidence=0.9, window_start=start, window_end=start + timedelta(days=days), goals=goals)


def test_a_plan_is_checked_for_each_goals_duration():
    plan = _day_plan([PlanGoal(title="Gym", duration_minutes=60), PlanGoal(title="Read", duration_minutes=30)])
    good = {"type": "plan_week", "goals": {"Gym": 1, "Read": 1}, "durations": {"Gym": 60, "Read": 30}}
    bad = {"type": "plan_week", "goals": {"Gym": 1, "Read": 1}, "durations": {"Gym": 60, "Read": 45}}

    assert score_case([good], [plan]).passed
    assert not score_case([bad], [plan]).passed


def test_a_plan_is_checked_for_a_goals_time_of_day():
    plan = _day_plan([PlanGoal(title="Gym", time_of_day="morning"), PlanGoal(title="Guitar", time_of_day="evening")])
    spec = {"type": "plan_week", "goals": {"Gym": 1, "Guitar": 1}, "time_of_day": {"Gym": "morning", "Guitar": "evening"}}
    wrong = {"type": "plan_week", "goals": {"Gym": 1, "Guitar": 1}, "time_of_day": {"Gym": "evening"}}

    assert score_case([spec], [plan]).passed
    assert not score_case([wrong], [plan]).passed


def test_a_plan_that_invents_extra_activities_fails_when_only_is_set():
    plan = _day_plan([PlanGoal(title="Gym"), PlanGoal(title="Meditate")])
    strict = {"type": "plan_week", "goals": {"Gym": 1}, "only": True}
    loose = {"type": "plan_week", "goals": {"Gym": 1}}

    assert not score_case([strict], [plan]).passed
    assert score_case([loose], [plan]).passed


def test_a_day_plan_must_cover_the_day_and_stay_within_it():
    plan = _day_plan([PlanGoal(title="Gym")])
    noon = datetime(2026, 11, 17, 12, 0, tzinfo=PT)
    day_spec = {"type": "plan_week", "goals": {"Gym": 1}, "contains": [noon], "max_span_days": 1}
    week_plan = _day_plan([PlanGoal(title="Gym")], days=7)
    wrong_day = {"type": "plan_week", "goals": {"Gym": 1}, "contains": [datetime(2026, 11, 20, 12, tzinfo=PT)]}

    assert score_case([day_spec], [plan]).passed
    assert not score_case([day_spec], [week_plan]).passed
    assert not score_case([wrong_day], [plan]).passed
