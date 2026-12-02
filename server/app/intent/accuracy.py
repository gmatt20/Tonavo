"""Scores the intent parser's output against a hand-written expectation set.

The intent layer is the product's highest-risk logic — time resolution,
ambiguity, and target selection — and a prompt or model change can silently
fix one case while breaking another. This module is the scorer, deliberately
pure and model-agnostic so both the benchmark script and its unit tests use
the same rules.

An expected action is a plain dict. It is strict where the product is strict
(which event a move targets, what time it resolves to) and loose where the
product is loose (a read window's exact boundary, a created event's wording):

    {"type": "update_event", "event_id": "evt_1", "new_start": dt, "new_end": dt}
    {"type": "create_event", "title": "Lunch", "start": dt, "end": dt}
    {"type": "delete_event", "event_id": "evt_1"}
    {"type": "query_schedule", "contains": [dt], "max_span_days": 1}
    {"type": "find_free_time", "contains": [dt], "max_span_days": 7, "duration_minutes": 60}

``create_event`` and ``block_time`` are treated as interchangeable: both simply
place an event on the calendar (``GoogleCalendarClient.apply`` handles them
identically), so a functional answer shouldn't fail on that label alone.
"""

import re
from dataclasses import dataclass, field
from datetime import datetime, timedelta

from app.schemas.actions import (
    Action,
    BlockTime,
    CreateEvent,
    DeleteEvent,
    FindFreeTime,
    PlanWeek,
    QuerySchedule,
    UpdateEvent,
)

#: How far a resolved time may drift from the expected instant. Tight enough
#: that a wrong hour still fails, loose enough that second/microsecond noise
#: (or a 09:00 vs 09:00:00 round trip) does not.
TIME_TOLERANCE = timedelta(seconds=60)

_CREATE_TYPES = {"create_event", "block_time"}


@dataclass
class CaseResult:
    passed: bool
    matched: int
    expected_total: int
    unmatched_produced: int
    notes: list[str] = field(default_factory=list)

    @property
    def summary(self) -> str:
        if self.passed:
            return "pass"
        parts = [f"{self.matched}/{self.expected_total} matched"]
        if self.unmatched_produced:
            parts.append(f"{self.unmatched_produced} unexpected")
        if self.notes:
            parts.append("; ".join(self.notes))
        return "fail (" + ", ".join(parts) + ")"


def score_case(
    expected: list[dict],
    produced: list[Action],
    *,
    expect_ambiguous: bool = False,
) -> CaseResult:
    """Compare a case's expected actions with what the parser produced.

    ``expect_ambiguous=True`` is for a reference that is genuinely unclear:
    the correct behavior is to ask (produce nothing) or to flag every action
    it does produce as ambiguous — never to confidently pick a target.
    """
    if expect_ambiguous:
        if produced and not all(action.ambiguous for action in produced):
            return CaseResult(
                passed=False,
                matched=0,
                expected_total=0,
                unmatched_produced=len(produced),
                notes=["acted on an unclear reference without flagging it"],
            )
        return CaseResult(passed=True, matched=0, expected_total=0, unmatched_produced=0)

    used = [False] * len(produced)
    matched = 0
    notes: list[str] = []
    for spec in expected:
        index = next(
            (i for i, action in enumerate(produced) if not used[i] and _matches(spec, action)),
            None,
        )
        if index is None:
            notes.append(f"missing {_describe(spec)}")
        else:
            used[index] = True
            matched += 1

    unmatched = sum(1 for was_used in used if not was_used)
    if unmatched:
        notes.append(f"{unmatched} unexpected action(s)")
    passed = matched == len(expected) and unmatched == 0
    return CaseResult(passed, matched, len(expected), unmatched, notes)


def _matches(spec: dict, action: Action) -> bool:
    spec_type = spec["type"]
    if spec_type in _CREATE_TYPES:
        return isinstance(action, (CreateEvent, BlockTime)) and _matches_create(spec, action.event)
    if spec_type == "update_event":
        return isinstance(action, UpdateEvent) and _matches_update(spec, action)
    if spec_type == "delete_event":
        return (
            isinstance(action, DeleteEvent)
            and _event_id_matches(spec["event_id"], action.event_id)
            and ("scope" not in spec or action.scope == spec["scope"])
        )
    if spec_type == "query_schedule":
        return isinstance(action, QuerySchedule) and _matches_read(spec, action)
    if spec_type == "find_free_time":
        return isinstance(action, FindFreeTime) and _matches_read(spec, action)
    if spec_type == "plan_week":
        return isinstance(action, PlanWeek) and _matches_plan(spec, action)
    return False


def _matches_create(spec: dict, event) -> bool:
    if "title" in spec and not _text_matches(spec["title"], event.title):
        return False
    if not _time_matches(spec.get("start"), event.start):
        return False
    if not _time_matches(spec.get("end"), event.end):
        return False
    if "recurrence" in spec and not _recurrence_matches(spec["recurrence"], event.recurrence):
        return False
    if "attendees" in spec:
        produced = {attendee.email for attendee in (event.attendees or [])}
        if produced != set(spec["attendees"]):
            return False
    if "location" in spec and not _text_matches(spec["location"], event.location):
        return False
    if "description" in spec and not _text_matches(spec["description"], event.description):
        return False
    return True


def _matches_update(spec: dict, action: UpdateEvent) -> bool:
    if not _event_id_matches(spec["event_id"], action.event_id):
        return False
    if "scope" in spec and action.scope != spec["scope"]:
        return False
    if not _time_matches(spec.get("new_start"), action.new_start):
        return False
    # A move may legitimately set only new_start (the server preserves the
    # event's own duration), so only compare new_end when the model supplied
    # one of its own.
    if "new_end" in spec and action.new_end is not None:
        if not _time_matches(spec["new_end"], action.new_end):
            return False
    if "new_title" in spec and not _text_matches(spec["new_title"], action.new_title):
        return False
    if "color_id" in spec:
        wanted = spec["color_id"]
        if wanted == "any":
            if action.color_id is None:
                return False
        elif action.color_id != wanted:
            return False
    return True


def _matches_plan(spec: dict, action: PlanWeek) -> bool:
    """Check a plan's goals by title and count, not its resolved times — the
    planner, not the model, decides those. Optionally also, per goal title:
    ``durations`` (minutes) and ``time_of_day``; for the plan as a whole:
    ``max_span_days``, ``contains`` (instants its window must cover) and
    ``only`` (no goals beyond the named ones — a plan must not invent
    activities the user never asked for)."""
    expected = spec.get("goals")
    if expected is not None:
        for title, count in expected.items():
            match = next((goal for goal in action.goals if _text_matches(title, goal.title)), None)
            if match is None or match.count != count:
                return False
            wanted_minutes = spec.get("durations", {}).get(title)
            if wanted_minutes is not None and match.duration_minutes != wanted_minutes:
                return False
            wanted_time = spec.get("time_of_day", {}).get(title)
            if wanted_time is not None and match.time_of_day != wanted_time:
                return False
        if spec.get("only") and len(action.goals) != len(expected):
            return False
    start, end = action.window_start, action.window_end
    if "max_span_days" in spec and (end <= start or (end - start) > timedelta(days=spec["max_span_days"])):
        return False
    return all(start <= anchor <= end for anchor in spec.get("contains", []))


def _matches_read(spec: dict, action) -> bool:
    if "duration_minutes" in spec and action.duration_minutes != spec["duration_minutes"]:
        return False
    start, end = action.window_start, action.window_end
    if end <= start:
        return False
    for anchor in spec.get("contains", []):
        if not (start <= anchor <= end):
            return False
    max_span = spec.get("max_span_days")
    if max_span is not None and (end - start) > timedelta(days=max_span):
        return False
    return True


def _time_matches(expected: datetime | None, actual: datetime | None) -> bool:
    if expected is None:
        return True
    if actual is None:
        return False
    return abs(actual - expected) <= TIME_TOLERANCE


def _event_id_matches(expected: str | list[str] | tuple[str, ...] | set[str], actual: str) -> bool:
    """An expected id may be a set of acceptable ids — a series edit is valid
    whether the model names the series master or one of its occurrences."""
    if isinstance(expected, (list, tuple, set)):
        return actual in expected
    return actual == expected


def _text_matches(expected: str, produced: str | None) -> bool:
    want = _normalize_title(expected)
    got = _normalize_title(produced or "")
    return bool(want) and bool(got) and (want == got or want in got or got in want)


def _normalize_title(value: str) -> str:
    return " ".join(re.sub(r"[^a-z0-9]+", " ", value.lower())).strip()


def _recurrence_matches(expected: str, produced: str | None) -> bool:
    if not produced:
        return False
    expected_freq, expected_days = _rrule(expected)
    produced_freq, produced_days = _rrule(produced)
    return expected_freq == produced_freq and expected_days == produced_days


def _rrule(rule: str) -> tuple[str | None, frozenset[str]]:
    """The frequency and weekday set of an RRULE, ignoring COUNT/BYHOUR/etc.
    so "every Tuesday and Thursday" matches regardless of how the model
    bounds or decorates the rule.
    """
    freq: str | None = None
    days: set[str] = set()
    for part in rule.replace("RRULE:", "").split(";"):
        key, _, value = part.partition("=")
        if key.upper() == "FREQ":
            freq = value.upper()
        elif key.upper() == "BYDAY":
            days = {day.strip().upper() for day in value.split(",") if day.strip()}
    return freq, frozenset(days)


def _describe(spec: dict) -> str:
    label = spec.get("type", "?")
    if "event_id" in spec:
        label += f" {spec['event_id']}"
    elif "title" in spec:
        label += f" {spec['title']!r}"
    return label
