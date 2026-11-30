"""Planning a single day rides on the same plan_week action as planning a
week. What changes is what the model is told, and the wording around it —
these pin the parts that are plain text but behave like logic: if the guidance
goes missing, "plan my day" quietly degrades into "plan my week".
"""

from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

from app.intent.claude import _SYSTEM_PROMPT
from app.main import _planning_status
from app.schemas.actions import PlanGoal, PlanWeek

PT = ZoneInfo("America/Los_Angeles")


def _plan(days: float) -> PlanWeek:
    start = datetime(2026, 12, 1, 0, 0, tzinfo=PT)
    return PlanWeek(
        confidence=0.9, window_start=start, window_end=start + timedelta(days=days), goals=[PlanGoal(title="Gym")]
    )


def test_the_prompt_teaches_a_single_day_plan_window():
    assert "plan a single day" in _SYSTEM_PROMPT
    assert "next day's midnight" in _SYSTEM_PROMPT


def test_the_prompt_says_not_to_invent_activities():
    assert "do not invent more activities" in _SYSTEM_PROMPT


def test_the_prompt_says_a_plan_follow_up_keeps_every_goal():
    assert "carrying every goal from that plan" in _SYSTEM_PROMPT


def test_the_prompt_leaves_time_of_day_open_unless_the_user_says_when():
    assert 'otherwise leave it "any"' in _SYSTEM_PROMPT


def test_a_one_day_plan_says_it_is_finding_time_in_your_day():
    assert _planning_status([_plan(1)]) == "Finding time in your day…"


def test_a_daylight_saving_day_is_still_a_day():
    assert _planning_status([_plan(1 + 1 / 24)]) == "Finding time in your day…"


def test_a_week_plan_still_says_week():
    assert _planning_status([_plan(7)]) == "Finding time in your week…"


def test_the_goal_count_description_covers_a_single_day():
    description = PlanGoal.model_json_schema()["properties"]["count"]["description"]
    assert "single day" in description
