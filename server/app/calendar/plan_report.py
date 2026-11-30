"""Says, in plain spoken words, what a plan left out.

The model writes its reply before the planner has looked at the calendar, so
it can only ever say "here's your plan". When the planner could not place
everything, this is what keeps the reply honest: it names what did not fit and
why, instead of letting a partial plan read as a complete one.
"""

from app.calendar.planner import UnplacedGoal


def unplaced_from_results(results: list[dict]) -> list[UnplacedGoal]:
    """The unplaced goals carried by plan results, as the planner reported them."""
    return [
        UnplacedGoal(
            title=item["title"],
            requested=item["requested"],
            placed=item["placed"],
            duration_minutes=item["duration_minutes"],
            time_of_day=item["time_of_day"],
        )
        for result in results
        for item in result.get("unplaced", [])
    ]


def describe_unplaced(unplaced: list[UnplacedGoal]) -> str:
    """One or two short sentences naming what did not fit and why."""
    if not unplaced:
        return ""
    sentence = f"I couldn't fit {_join([_item(goal) for goal in unplaced])}."
    times = {goal.time_of_day for goal in unplaced}
    if len(times) == 1 and (only := next(iter(times))) != "any":
        return f"{sentence} There's no room left in the {only}. Want me to try another time?"
    return f"{sentence} There wasn't an opening long enough."


def _item(goal: UnplacedGoal) -> str:
    if goal.placed == 0 and goal.requested == 1:
        return f"{goal.title} for {_duration(goal.duration_minutes)}"
    if goal.placed == 0:
        return f"any of the {goal.requested} {goal.title} sessions"
    return f"{goal.missing} of the {goal.requested} {goal.title} sessions"


def _duration(minutes: int) -> str:
    if minutes == 60:
        return "an hour"
    if minutes % 60 == 0:
        return f"{minutes // 60} hours"
    return f"{minutes} minutes"


def _join(items: list[str]) -> str:
    if len(items) <= 2:
        return " or ".join(items)
    return ", ".join(items[:-1]) + f", or {items[-1]}"
