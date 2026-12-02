"""Scores the intent parser against a hand-written expectation set.

Latency is measured by ``bench_latency.py``; this measures whether Tonavo did
the *right thing* — picked the right event, resolved the right times, and asked
instead of guessing when a reference was unclear. Run it after any change to
the system prompt, the action schema, or the model:

    uv run python scripts/bench_accuracy.py
    uv run python scripts/bench_accuracy.py --model claude-haiku-4-5-20251001
    uv run python scripts/bench_accuracy.py --json
    uv run python scripts/bench_accuracy.py --check   # no API calls

The calendar and "now" are fixed (a specific Monday in November 2026), so
every expected timestamp is deterministic and results are comparable run over
run. Real model calls are made here — one per case per run — so this is
deliberately not part of the default ``pytest`` suite.
"""

import argparse
import asyncio
import json
import sys
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import app.intent.claude as claude_module  # noqa: E402
from app.config import settings  # noqa: E402
from app.intent.accuracy import CaseResult, score_case  # noqa: E402
from app.intent.claude import ClaudeIntentParser  # noqa: E402
from app.intent.conversation import ConversationOutcome, ConversationTurn  # noqa: E402
from app.schemas.actions import CreateEvent, EventDetails, FindFreeTime, UpdateEvent  # noqa: E402

PT = ZoneInfo("America/Los_Angeles")
TIMEZONE = "America/Los_Angeles"
#: A Monday morning, so weekday-relative commands ("Thursday", "tomorrow")
#: have one unambiguous answer and the expected times are deterministic.
NOW = datetime(2026, 11, 16, 9, 0, tzinfo=PT)

MON, TUE, WED, THU, FRI, SAT, SUN = range(7)


def day(offset: int) -> datetime:
    """Midnight of the Monday + ``offset`` day in the fixed week."""
    return NOW.replace(hour=0, minute=0, second=0, microsecond=0) + timedelta(days=offset)


def at(offset: int, hour: int, minute: int = 0) -> datetime:
    return day(offset) + timedelta(hours=hour, minutes=minute)


def _iso(value: datetime) -> str:
    return value.isoformat()


# --- Expected-action constructors -----------------------------------------


def update(event_id, *, new_start=None, new_end=None, new_title=None, color_id=None, scope=None) -> dict:
    spec = {"type": "update_event", "event_id": event_id}
    if new_title is not None:
        spec["new_title"] = new_title
    if new_start is not None:
        spec["new_start"] = new_start
    if new_end is not None:
        spec["new_end"] = new_end
    if color_id is not None:
        spec["color_id"] = color_id
    if scope is not None:
        spec["scope"] = scope
    return spec


def create(
    title: str,
    start: datetime,
    end: datetime | None = None,
    recurrence: str | None = None,
    attendees: list[str] | None = None,
    location: str | None = None,
    description: str | None = None,
) -> dict:
    """A created event. ``end`` is only asserted when the transcript actually
    pins a duration ("from 9 to 11", "for 30 minutes"); otherwise the model's
    sane-default length is a judgment call, not a correctness failure.
    """
    spec = {"type": "create_event", "title": title, "start": start}
    if end is not None:
        spec["end"] = end
    if recurrence:
        spec["recurrence"] = recurrence
    if attendees:
        spec["attendees"] = attendees
    if location:
        spec["location"] = location
    if description:
        spec["description"] = description
    return spec


def block(title: str, start: datetime, end: datetime) -> dict:
    # Scored identically to create_event — both just place an event.
    return {"type": "create_event", "title": title, "start": start, "end": end}


def delete(event_id, *, scope=None) -> dict:
    spec = {"type": "delete_event", "event_id": event_id}
    if scope is not None:
        spec["scope"] = scope
    return spec


def query(*contains: datetime, max_span_days: float = 1) -> dict:
    return {"type": "query_schedule", "contains": list(contains), "max_span_days": max_span_days}


def free(*contains: datetime, max_span_days: float = 7, duration_minutes: int | None = None) -> dict:
    spec = {"type": "find_free_time", "contains": list(contains), "max_span_days": max_span_days}
    if duration_minutes is not None:
        spec["duration_minutes"] = duration_minutes
    return spec


# --- The fixed calendar ----------------------------------------------------


def _event(event_id: str, title: str, start: datetime, end: datetime, **extra) -> dict:
    return {
        "id": event_id,
        "summary": title,
        "start": {"dateTime": _iso(start)},
        "end": {"dateTime": _iso(end)},
        **extra,
    }


def calendar_events() -> list[dict]:
    work = {"calendarId": "work@example.com", "calendarSummary": "Work"}
    return [
        _event("evt_standup_mon", "Standup", at(MON, 9, 30), at(MON, 10), recurringEventId="series_standup"),
        _event("evt_3pm_mon", "1:1 with Sam", at(MON, 15), at(MON, 16),
               attendees=[{"email": "sam@example.com", "displayName": "Sam"}]),
        _event("evt_design_tue", "Design review", at(TUE, 10), at(TUE, 11), **work),
        _event("evt_gym_tue", "Gym", at(TUE, 14), at(TUE, 15)),
        _event("evt_standup_wed", "Standup", at(WED, 9, 30), at(WED, 10), recurringEventId="series_standup"),
        _event("evt_lunch_wed", "Lunch with Alex", at(WED, 13), at(WED, 14)),
        _event("evt_projectsync_wed", "Project sync", at(WED, 15), at(WED, 16), **work),
        _event("evt_1on1_thu", "1:1 with Sam", at(THU, 16), at(THU, 17),
               attendees=[{"email": "sam@example.com", "displayName": "Sam"}]),
        _event("evt_sync_fri", "Team sync", at(FRI, 9), at(FRI, 10), **work),
        _event("evt_dentist_sat", "Dentist appointment", at(SAT, 10), at(SAT, 11)),
        _event("evt_oss_fri", "Open Source Development", at(FRI, 15), at(FRI, 17)),
    ]


def calendar_context() -> dict:
    return {"now": _iso(NOW), "events": calendar_events()}


# --- The cases -------------------------------------------------------------


@dataclass
class Case:
    transcript: str
    expected: list[dict] = field(default_factory=list)
    expect_ambiguous: bool = False
    #: Prior widget turns, so a correction ("no, Thursday", "the other one")
    #: is judged against the same conversation a live follow-up would carry.
    conversation: list[ConversationTurn] = field(default_factory=list)


#: Push/pull/legs cycled Monday to Saturday at 4pm: one repeating event per title.
_PUSH_PULL_LEGS = [
    {"type": "create_event", "title": "Push", "start": at(MON, 16), "recurrence": "RRULE:FREQ=WEEKLY;BYDAY=MO,TH"},
    {"type": "create_event", "title": "Pull", "start": at(TUE, 16), "recurrence": "RRULE:FREQ=WEEKLY;BYDAY=TU,FR"},
    {"type": "create_event", "title": "Leg", "start": at(WED, 16), "recurrence": "RRULE:FREQ=WEEKLY;BYDAY=WE,SA"},
]

CASES: list[Case] = [
    # Reading the calendar.
    Case("What do I have today?", [query(at(MON, 15), max_span_days=2)]),
    Case("What's on my calendar tomorrow?", [query(at(TUE, 10), max_span_days=2)]),
    Case("Show me my schedule for Friday.", [query(at(FRI, 9), max_span_days=2)]),
    Case("What does this week look like?", [query(at(TUE, 10), at(FRI, 9), max_span_days=8)]),
    Case("Show me next week.", [query(at(MON + 7, 12), max_span_days=8)]),
    Case("What's this weekend look like?", [query(at(SAT, 10), max_span_days=4)]),
    Case("Do I have anything on Thursday?", [query(at(THU, 16), max_span_days=2)]),
    Case("What's my day look like?", [query(at(MON, 15), max_span_days=2)]),
    Case("What's happening tomorrow afternoon?", [query(at(TUE, 14), max_span_days=2)]),
    Case("Do I have anything after lunch today?", [query(at(MON, 15), max_span_days=2)]),
    # Finding free time.
    Case("When am I free for an hour this week?", [free(at(TUE, 12), max_span_days=8, duration_minutes=60)]),
    Case("Find me thirty minutes tomorrow.", [free(at(TUE, 12), max_span_days=2, duration_minutes=30)]),
    Case("Do I have a free hour on Thursday?", [free(at(THU, 12), max_span_days=2, duration_minutes=60)]),
    Case("Find a two-hour slot on Friday afternoon.", [free(at(FRI, 14), max_span_days=2, duration_minutes=120)]),
    Case("When am I free for 30 minutes today?", [free(at(MON, 12), max_span_days=2, duration_minutes=30)]),
    # Creating events.
    Case("Schedule a call with Sam tomorrow at 2pm.", [create("Call with Sam", at(TUE, 14))]),
    Case("Lunch with Alex on Friday at noon.", [create("Lunch with Alex", at(FRI, 12))]),
    Case("Block focus time tomorrow morning from 9 to 11.", [block("Focus time", at(TUE, 9), at(TUE, 11))]),
    Case("Add a dentist appointment Thursday from 3 to 4.", [create("Dentist Appointment", at(THU, 15), at(THU, 16))]),
    Case("Book a 30-minute sync with Lee on Wednesday at 2.", [create("Sync with Lee", at(WED, 14), at(WED, 14, 30))]),
    Case("Gym every Tuesday and Thursday at 6pm.", [
        create("Gym", at(TUE, 18), recurrence="RRULE:FREQ=WEEKLY;BYDAY=TU,TH")
    ]),
    Case("Team sync every Monday at 10am.", [
        create("Team sync", at(MON, 10), recurrence="RRULE:FREQ=WEEKLY;BYDAY=MO")
    ]),
    Case("Add a weekly review every Friday at 4pm.", [
        create("Weekly review", at(FRI, 16), recurrence="RRULE:FREQ=WEEKLY;BYDAY=FR")
    ]),
    # A stated time is a fixed schedule — a repeating event, never a plan_week,
    # which cannot hold an exact time and moved it to 2 PM. Push/pull/legs is a
    # rotation, so it is one repeating event per title (see below); only the
    # time, the days and the first word of each title are asserted.
    Case("Schedule push pull legs days Monday through Saturday at 4pm for one hour.", _PUSH_PULL_LEGS),
    Case("schedule push pull leg days monday through saturday 4pm", _PUSH_PULL_LEGS),
    # A rotation is one repeating event per title, not a single combined title.
    Case("Schedule gym Monday through Saturday at 4pm, rotating push, pull, legs, starting with push on Monday.", _PUSH_PULL_LEGS),
    Case("Put gym on my calendar every weekday at 5pm.", [
        {"type": "create_event", "start": at(MON, 17), "recurrence": "RRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR"}
    ]),
    Case("Schedule lunch with Sam next Tuesday at 12:30.", expect_ambiguous=True),
    Case("Block my afternoon tomorrow from 1 to 4 for deep work.", [block("Deep work", at(TUE, 13), at(TUE, 16))]),
    Case("Add a coffee break tomorrow at 3 for 30 minutes.", [create("Coffee break", at(TUE, 15), at(TUE, 15, 30))]),
    # Guests, location, and notes — what makes scheduling with other people work.
    Case(
        "Set up lunch with Sam on Thursday at noon and invite him.",
        [create("Lunch with Sam", at(THU, 12), attendees=["sam@example.com"])],
    ),
    Case(
        "Book a project kickoff Monday at 2 at the office.",
        [create("Project kickoff", at(MON, 14), location="office")],
    ),
    Case(
        "Schedule a design sync Tuesday at 4 with the note bring the Q4 deck.",
        [create("Design sync", at(TUE, 16), description="bring the Q4 deck")],
    ),
    # Moving events.
    Case("Move my 3pm to Thursday at 3.", [update("evt_3pm_mon", new_start=at(THU, 15), new_end=at(THU, 16))]),
    Case("Move the design review to 2pm.", [update("evt_design_tue", new_start=at(TUE, 14), new_end=at(TUE, 15))]),
    Case("Rename my dentist appointment to Dentist Cleaning.", [
        update("evt_dentist_sat", new_title="Dentist Cleaning")
    ]),
    Case("Rename my standups to Daily Standup.", [
        update(["series_standup", "evt_standup_mon", "evt_standup_wed"], new_title="Daily Standup", scope="series")
    ]),
    Case("Reschedule my dentist to Friday at 2.", [update("evt_dentist_sat", new_start=at(FRI, 14), new_end=at(FRI, 15))]),
    Case("Move my lunch with Alex to 2pm.", [update("evt_lunch_wed", new_start=at(WED, 14), new_end=at(WED, 15))]),
    Case("Shift my gym on Tuesday an hour later.", [update("evt_gym_tue", new_start=at(TUE, 15), new_end=at(TUE, 16))]),
    Case("Move my team sync to 11am.", [update("evt_sync_fri", new_start=at(FRI, 11), new_end=at(FRI, 12))]),
    Case("Make my 3pm red.", [update("evt_3pm_mon", color_id="any")]),
    Case("Move my standup on Wednesday to 10am.", [update("evt_standup_wed", new_start=at(WED, 10), new_end=at(WED, 10, 30))]),
    Case("Move my 3pm an hour later.", [update("evt_3pm_mon", new_start=at(MON, 16), new_end=at(MON, 17))]),
    Case("Reschedule the design review to Thursday at 10.", [update("evt_design_tue", new_start=at(THU, 10), new_end=at(THU, 11))]),
    Case("push my 3pm to thursday", [update("evt_3pm_mon", new_start=at(THU, 15), new_end=at(THU, 16))]),
    Case("move the design review an hour later", [update("evt_design_tue", new_start=at(TUE, 11), new_end=at(TUE, 12))]),
    Case("move my 3pm with sam to 4", [update("evt_3pm_mon", new_start=at(MON, 16), new_end=at(MON, 17))]),
    # Whole-series edits — the case that used to fall through to Google Calendar.
    Case(
        "Move all my standups to 10am.",
        [update(
            ["series_standup", "evt_standup_mon", "evt_standup_wed"],
            scope="series", new_start=at(MON, 10), new_end=at(MON, 10, 30),
        )],
    ),
    # Planning a week from a goal.
    Case(
        "I need gym three times, two afternoons on the project, and Friday evening free.",
        [{"type": "plan_week", "goals": {"Gym": 3, "Project": 2}}],
    ),
    # Planning a single day around what is already there.
    Case(
        "Plan my day: gym for an hour, read for 30 minutes, and play guitar for 30 minutes.",
        [{
            "type": "plan_week", "goals": {"Gym": 1, "Read": 1, "Guitar": 1}, "only": True,
            "durations": {"Gym": 60, "Read": 30, "Guitar": 30}, "contains": [at(MON, 15)], "max_span_days": 1,
        }],
    ),
    Case(
        "Plan tomorrow with an hour at the gym in the morning and 30 minutes of guitar after dinner.",
        [{
            "type": "plan_week", "goals": {"Gym": 1, "Guitar": 1}, "only": True,
            "time_of_day": {"Gym": "morning", "Guitar": "evening"}, "contains": [at(TUE, 15)], "max_span_days": 1,
        }],
    ),
    Case(
        "Plan a day for me where I can go to the gym for an hour, read for an hour, and so on.",
        [{
            "type": "plan_week", "goals": {"Gym": 1, "Read": 1}, "only": True,
            "contains": [at(MON, 15)], "max_span_days": 1,
        }],
    ),
    # Deleting events.
    Case("Cancel my dentist appointment.", [delete("evt_dentist_sat")]),
    Case("Delete the design review.", [delete("evt_design_tue")]),
    Case("Cancel my standup on Wednesday.", [delete("evt_standup_wed")]),
    Case("Remove my gym on Tuesday.", [delete("evt_gym_tue")]),
    Case("Cancel my team sync on Friday.", [delete("evt_sync_fri")]),
    Case("Cancel my 3pm.", [delete("evt_3pm_mon")]),
    Case("Cancel my lunch with Alex.", [delete("evt_lunch_wed")]),
    Case("Cancel all my standups this week.", [delete("evt_standup_mon"), delete("evt_standup_wed")]),
    Case("cancel dentist", [delete("evt_dentist_sat")]),
    Case(
        "Cancel the entire standup series.",
        [delete(["series_standup", "evt_standup_mon", "evt_standup_wed"], scope="series")],
    ),
    # Unclear references — the correct behavior is to ask, never to guess.
    Case("Move my 1:1 with Sam to Friday at 2.", expect_ambiguous=True),
    Case("Cancel my 1:1 with Sam.", expect_ambiguous=True),
    Case("Move my 3pm.", expect_ambiguous=True),
    # Tapping an offered opening is the move of the event being discussed, not
    # a new event: the original used to stay put while a copy appeared.
    Case(
        "Book it on Saturday, November 21 at 12:00 PM.",
        [update("evt_oss_fri", new_start=at(SAT, 12))],
        conversation=[
            ConversationTurn(
                kind="command",
                transcript="Schedule a forty minute running session starting at 8AM Mondays, Wednesdays, and Fridays.",
                reply="Got it, Mondays, Wednesdays, and Fridays at 8 for forty minutes.",
                outcomes=[
                    ConversationOutcome(
                        action=CreateEvent(
                            confidence=0.9,
                            event=EventDetails(
                                title="Running Session", start=at(MON, 8), end=at(MON, 8, 40),
                                recurrence="RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR",
                            ),
                        ),
                        status="applied",
                    )
                ],
            ),
            ConversationTurn(
                kind="command",
                transcript="Now could you schedule the open source development on a different time since Friday "
                           "is a little bit too chaotic? What would you suggest?",
                reply="Open Source Development is on Friday from 3 to 5. Friday's packed, so I'd look at Saturday "
                      "afternoon or Sunday. I've pulled up a few open spots for you to pick from.",
                outcomes=[
                    ConversationOutcome(
                        action=FindFreeTime(confidence=0.9, window_start=at(SAT, 12), window_end=at(SUN, 18), duration_minutes=120),
                        status="ok",
                    )
                ],
            ),
        ],
    ),
    # One-breath corrections. The first turn ends held back or asking, so the
    # second turn is judged against the same conversation a live follow-up
    # would carry — this is what makes a mishearing cheap to fix.
    Case(
        "The Thursday one.",
        [delete("evt_1on1_thu")],
        conversation=[
            ConversationTurn(
                kind="command",
                transcript="Cancel my 1:1 with Sam.",
                reply="Which 1:1 — the one Monday at 3, or Thursday at 4?",
            ),
        ],
    ),
    Case(
        "No, make it 2pm.",
        [create("Meeting", at(TUE, 14))],
        conversation=[
            ConversationTurn(
                kind="command",
                transcript="Schedule a meeting at 10am on Tuesday.",
                reply="That overlaps “Design review” (10–11). Nothing's booked yet — confirm if you want it anyway.",
                outcomes=[
                    ConversationOutcome(
                        action=CreateEvent(
                            confidence=0.9,
                            event=EventDetails(title="Meeting", start=at(TUE, 10), end=at(TUE, 10, 30)),
                        ),
                        status="needs_confirmation",
                    )
                ],
            ),
        ],
    ),
    Case(
        "No, Thursday.",
        [update("evt_3pm_mon", new_start=at(THU, 15), new_end=at(THU, 16))],
        conversation=[
            ConversationTurn(
                kind="command",
                transcript="Move my 3pm to Wednesday.",
                reply="That overlaps “Project sync” (3–4). Nothing's booked yet — confirm if you want it anyway.",
                outcomes=[
                    ConversationOutcome(
                        action=UpdateEvent(
                            confidence=0.9,
                            event_id="evt_3pm_mon",
                            new_start=at(WED, 15),
                            new_end=at(WED, 16),
                        ),
                        status="needs_confirmation",
                    )
                ],
            ),
        ],
    ),
]


# --- Runner ----------------------------------------------------------------


def _install_fixed_clock() -> None:
    """Pin the prompt's "Current time" line to NOW so relative dates resolve
    the same way on every run, regardless of when the benchmark is executed.
    """
    def fixed(user_timezone: str) -> str:
        return NOW.strftime("%A, %B %-d, %Y, %-I:%M %p %Z")

    claude_module._current_time_grounding = fixed


def _check_cases() -> list[str]:
    """Validate the case set offline: every referenced event exists and every
    expected time range is sane. Returns a list of problems (empty = clean).
    """
    problems: list[str] = []
    events = calendar_events()
    known_ids = {event["id"] for event in events}
    # Series masters are addressable too, even though they never appear as
    # their own expanded occurrence.
    known_ids.update(event["recurringEventId"] for event in events if event.get("recurringEventId"))
    for index, case in enumerate(CASES):
        if not case.transcript.strip():
            problems.append(f"case {index}: empty transcript")
        for spec in case.expected:
            spec_type = spec.get("type")
            if spec_type in ("update_event", "delete_event"):
                expected_ids = spec.get("event_id")
                if isinstance(expected_ids, (list, tuple, set)):
                    if not any(event_id in known_ids for event_id in expected_ids):
                        problems.append(f"case {index}: no known event id in {expected_ids!r}")
                elif expected_ids not in known_ids:
                    problems.append(f"case {index}: unknown event id {expected_ids!r}")
            if spec_type in ("create_event", "block_time"):
                if "end" in spec and not (spec["start"] < spec["end"]):
                    problems.append(f"case {index}: start is not before end")
    return problems


async def _run_case(parser: ClaudeIntentParser, case: Case) -> CaseResult:
    result = await parser.parse(
        case.transcript, calendar_context(), TIMEZONE, conversation=case.conversation
    )
    return score_case(case.expected, result.actions, expect_ambiguous=case.expect_ambiguous)


async def main() -> int:
    parser_args = argparse.ArgumentParser(description=__doc__)
    parser_args.add_argument("--model", help="Override settings.intent_model for this run.")
    parser_args.add_argument("--runs", type=int, default=1, help="Runs per case (default 1).")
    parser_args.add_argument("--limit", type=int, help="Only run the first N cases.")
    parser_args.add_argument("--filter", help="Only run cases whose transcript contains this text.")
    parser_args.add_argument("--json", action="store_true", help="Print structured results.")
    parser_args.add_argument("--check", action="store_true", help="Validate cases only; no API calls.")
    parser_args.add_argument("--verbose", action="store_true", help="Show every case, not just failures.")
    args = parser_args.parse_args()

    problems = _check_cases()
    if problems:
        print("Case set has problems:", file=sys.stderr)
        for problem in problems:
            print(f"  - {problem}", file=sys.stderr)
        return 2

    if args.check:
        print(f"Checked {len(CASES)} cases against {len(calendar_events())} events — all reference real events.")
        return 0

    if args.model:
        settings.intent_model = args.model
    if not settings.anthropic_api_key:
        print("ANTHROPIC_API_KEY is not set; cannot run the accuracy benchmark.", file=sys.stderr)
        return 2

    _install_fixed_clock()
    parser = ClaudeIntentParser()
    cases = CASES[: args.limit] if args.limit else CASES
    if args.filter:
        needle = args.filter.lower()
        cases = [case for case in cases if needle in case.transcript.lower()]
    if not cases:
        print("No cases matched the filter.", file=sys.stderr)
        return 2

    results: list[dict] = []
    for index, case in enumerate(cases, start=1):
        for _ in range(max(1, args.runs)):
            outcome = await _run_case(parser, case)
            results.append({"transcript": case.transcript, "passed": outcome.passed, "summary": outcome.summary})
            if not args.json and (args.verbose or not outcome.passed):
                mark = "PASS" if outcome.passed else "FAIL"
                print(f"[{mark}] {case.transcript}\n       {outcome.summary}")

    passed = sum(1 for result in results if result["passed"])
    total = len(results)

    if args.json:
        print(json.dumps({
            "model": settings.intent_model,
            "passed": passed,
            "total": total,
            "accuracy": round(passed / total, 3) if total else 0.0,
            "results": results,
        }, indent=2))
    else:
        print("-" * 72)
        print(f"{passed}/{total} passed ({passed / total:.0%})  —  model: {settings.intent_model}")
    return 0 if passed == total else 1


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
