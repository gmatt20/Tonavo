"""What a plan left out is said in plain words: the model's own reply is
written before the planner looks at the calendar, so this is what keeps a
partial plan from sounding like a complete one.
"""

from app.calendar.plan_report import describe_unplaced, unplaced_from_results
from app.calendar.planner import UnplacedGoal


def _goal(title="Guitar", requested=1, placed=0, minutes=30, time_of_day="any") -> UnplacedGoal:
    return UnplacedGoal(title, requested, placed, minutes, time_of_day)


def test_nothing_left_out_says_nothing():
    assert describe_unplaced([]) == ""


def test_one_missing_activity_is_named_with_its_length():
    assert describe_unplaced([_goal()]) == "I couldn't fit Guitar for 30 minutes. There wasn't an opening long enough."


def test_an_hour_and_whole_hours_are_spoken_naturally():
    assert "Gym for an hour" in describe_unplaced([_goal("Gym", minutes=60)])
    assert "Study for 2 hours" in describe_unplaced([_goal("Study", minutes=120)])


def test_two_missing_activities_are_joined_with_or():
    reply = describe_unplaced([_goal("Gym", minutes=60), _goal("Guitar")])
    assert "I couldn't fit Gym for an hour or Guitar for 30 minutes." in reply


def test_three_or_more_use_a_serial_or():
    reply = describe_unplaced([_goal("A"), _goal("B"), _goal("C")])
    assert "A for 30 minutes, B for 30 minutes, or C for 30 minutes" in reply


def test_a_repeating_goal_says_how_many_sessions_fit_and_how_many_did_not():
    assert "1 of the 3 Gym sessions" in describe_unplaced([_goal("Gym", requested=3, placed=2, minutes=60)])
    assert "any of the 3 Gym sessions" in describe_unplaced([_goal("Gym", requested=3, placed=0, minutes=60)])


def test_a_full_time_of_day_is_named_and_another_is_offered():
    reply = describe_unplaced([_goal(time_of_day="evening")])
    assert "There's no room left in the evening. Want me to try another time?" in reply


def test_mixed_times_of_day_fall_back_to_the_general_reason():
    reply = describe_unplaced([_goal("Gym", time_of_day="morning"), _goal("Guitar", time_of_day="evening")])
    assert reply.endswith("There wasn't an opening long enough.")


def test_unplaced_goals_are_read_back_from_plan_results():
    results = [
        {"status": "ok"},
        {"status": "ok", "unplaced": [
            {"title": "Guitar", "requested": 2, "placed": 1, "duration_minutes": 30, "time_of_day": "any"}
        ]},
    ]
    assert unplaced_from_results(results) == [_goal(requested=2, placed=1)]
