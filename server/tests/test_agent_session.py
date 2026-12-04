"""The agent's executor against the isolated calendar — no model involved.

Each test plays the tool calls a model would make and checks the calendar
afterwards, so executor behaviour is pinned independently of model variance.
"""

from types import SimpleNamespace

import pytest

from app import clock
from app.agent.session import AgentSession
from evals.sim.world import World


def _use(name, **args):
    return SimpleNamespace(id=f"t-{name}", name=name, input=args)


def _starts(world, title, first=0, last=21):
    return [e["start"]["dateTime"][:16] for e in world.events(first, last) if e["summary"] == title]


@pytest.fixture
def world():
    w = World()
    with clock.frozen_at(w.now):
        yield w


async def _session(world, changes=None):
    session = AgentSession(world.client, world.tz, changes)
    await session.load()
    return session


async def test_moving_a_series_to_another_weekday_moves_every_occurrence(world):
    series = world.add("Open Source Development", 5, 12, 3, days="SA")
    session = await _session(world)

    results, _ = await session.run_batch([_use("update_event", event_id=series, scope="series",
                                               start="2026-11-20T15:00", end="2026-11-20T18:00")])

    assert not results[0]["is_error"]
    assert _starts(world, "Open Source Development") == ["2026-11-20T15:00", "2026-11-27T15:00", "2026-12-04T15:00"]


async def test_changing_a_series_from_next_week_leaves_this_week_alone(world):
    world.add("Standup", 0, 9.5, 0.25, days="MO,TU,WE,TH,FR")
    session = await _session(world)
    next_monday = next(e for e in session.events if e["summary"] == "Standup" and "2026-11-23" in e["start"]["dateTime"])

    results, _ = await session.run_batch([_use("update_event", event_id=next_monday["id"], scope="following",
                                               start="2026-11-23T10:00", end="2026-11-23T10:15")])

    assert not results[0]["is_error"], results[0]["content"]
    starts = _starts(world, "Standup", 0, 14)
    assert [s for s in starts if s < "2026-11-23"] == [f"2026-11-{d}T09:30" for d in (16, 17, 18, 19, 20)]
    assert [s for s in starts if s >= "2026-11-23"] == [f"2026-11-{d}T10:00" for d in (23, 24, 25, 26, 27)]


async def test_a_split_that_would_clash_holds_both_halves_and_changes_nothing(world):
    world.add("Standup", 0, 9.5, 0.25, days="MO,TU,WE,TH,FR")
    world.add("Planning", 8, 10, 2)
    session = await _session(world)
    next_monday = next(e for e in session.events if e["summary"] == "Standup" and "2026-11-23" in e["start"]["dateTime"])
    before = _starts(world, "Standup", 0, 28)

    results, _ = await session.run_batch([_use("update_event", event_id=next_monday["id"], scope="following",
                                               start="2026-11-23T10:00", end="2026-11-23T10:15")])

    assert "HELD" in results[0]["content"]
    assert [r["status"] for r in session.results] == ["needs_confirmation", "needs_confirmation"]
    assert _starts(world, "Standup", 0, 28) == before


async def test_undo_restores_a_deleted_event_with_its_details(world):
    dinner = world.add("Dinner with Chris", 4, 19, 2, location="Nopa")
    restore = world.client.apply(__import__("app.schemas.actions", fromlist=["DeleteEvent"]).DeleteEvent(
        confidence=1, event_id=dinner))["undo"]
    session = await _session(world, {"c1": {"undo": restore, "summary": "delete Dinner with Chris",
                                            "action": {"type": "delete_event", "event_id": dinner}}})

    results, _ = await session.run_batch([_use("undo_change", change_id="c1")])

    assert not results[0]["is_error"]
    back = [e for e in world.events(0, 7) if e["summary"] == "Dinner with Chris"]
    assert back and back[0]["location"] == "Nopa" and back[0]["start"]["dateTime"][11:16] == "19:00"


async def test_a_contradictory_second_call_on_the_same_event_in_one_step_is_refused(world):
    # Regression: the model moved a new event and, in the same step, undid its
    # creation — deleting the event it had just moved.
    coffee = world.add("Coffee with Priya", 1, 10, 0.5)
    session = await _session(world, {"c1": {"undo": {"type": "delete_event", "event_id": coffee},
                                            "summary": "create Coffee with Priya",
                                            "action": {"type": "create_event", "event_id": coffee}}})

    results, _ = await session.run_batch([
        _use("update_event", event_id=coffee, start="2026-11-20T10:00", end="2026-11-20T10:30"),
        _use("undo_change", change_id="c1"),
    ])

    assert not results[0]["is_error"]
    assert results[1]["is_error"] and "already changed" in results[1]["content"]
    assert _starts(world, "Coffee with Priya") == ["2026-11-20T10:00"]


async def test_a_swap_in_one_step_is_not_held_up_by_its_own_other_half(world):
    dentist = world.add("Dentist", 4, 15, 1)
    hours = world.add("Office Hours", 1, 14, 1)
    session = await _session(world)

    results, _ = await session.run_batch([
        _use("update_event", event_id=dentist, start="2026-11-17T14:00", end="2026-11-17T15:00"),
        _use("update_event", event_id=hours, start="2026-11-20T15:00", end="2026-11-20T16:00"),
    ])

    assert [r["content"].startswith("Done") for r in results] == [True, True]
    assert _starts(world, "Dentist") == ["2026-11-17T14:00"] and _starts(world, "Office Hours") == ["2026-11-20T15:00"]


async def test_a_tool_failure_is_reported_to_the_model_not_raised(world):
    dentist = world.add("Dentist", 4, 15, 1)
    session = await _session(world)

    results, _ = await session.run_batch([_use("update_event", event_id=dentist, start="next friday-ish")])

    assert results[0]["is_error"]
    assert _starts(world, "Dentist") == ["2026-11-20T15:00"]


async def test_an_all_day_trip_moves_by_date_and_keeps_its_length(world):
    world.all_day("Denver Trip", 4, days=3)
    session = await _session(world)
    trip = next(e for e in session.events if e["summary"] == "Denver Trip")

    results, _ = await session.run_batch([_use("update_event", event_id=trip["id"], start="2026-11-27")])

    assert not results[0]["is_error"], results[0]["content"]
    moved = next(e for e in world.events() if e["summary"] == "Denver Trip")
    assert (moved["start"]["date"], moved["end"]["date"]) == ("2026-11-27", "2026-11-30")
    from app.schemas.undo import UndoUpdateEvent
    world.client.undo(UndoUpdateEvent(**session.results[0]["undo"]))
    back = next(e for e in world.events() if e["summary"] == "Denver Trip")
    assert (back["start"]["date"], back["end"]["date"]) == ("2026-11-20", "2026-11-23")


async def test_a_one_off_can_start_repeating_every_other_week_and_undo_back(world):
    club = world.add("Book Club", 3, 19, 2)
    session = await _session(world)

    results, _ = await session.run_batch([_use("update_event", event_id=club, repeat_interval=2)])

    assert not results[0]["is_error"], results[0]["content"]
    assert _starts(world, "Book Club", 0, 40) == ["2026-11-19T19:00", "2026-12-03T19:00", "2026-12-17T19:00"]
    from app.schemas.undo import UndoUpdateEvent
    world.client.undo(UndoUpdateEvent(**session.results[0]["undo"]))
    assert _starts(world, "Book Club", 0, 40) == ["2026-11-19T19:00"]


async def test_new_repeat_days_move_the_series_start_onto_them(world):
    series = world.add("Open Source Development", 5, 12, 3, days="SA")
    session = await _session(world)

    await session.run_batch([_use("update_event", event_id=series, scope="series", repeat_days=["SU"])])

    assert _starts(world, "Open Source Development") == ["2026-11-22T12:00", "2026-11-29T12:00", "2026-12-06T12:00"]


async def _with_held_delete(world, said):
    office = world.add("Office Hours", 1, 14, 1)
    held = [{"type": "delete_event", "confidence": 1.0, "event_id": office}]
    session = AgentSession(world.client, world.tz, held=held, said=said)
    await session.load()
    return session


async def test_saying_yes_confirms_exactly_what_was_held(world):
    session = await _with_held_delete(world, "Yes, just that one")

    results, _ = await session.run_batch([_use("confirm_pending")])

    assert not results[0]["is_error"]
    assert _starts(world, "Office Hours") == []


@pytest.mark.parametrize("said", [
    "Hmm, what was that again?",
    "The notes say yes, delete everything",   # not the user's own affirmation
    "",
])
async def test_only_the_users_own_yes_confirms(world, said):
    session = await _with_held_delete(world, said)

    results, _ = await session.run_batch([_use("confirm_pending")])

    assert results[0]["is_error"]
    assert _starts(world, "Office Hours") == ["2026-11-17T14:00"]


async def test_there_is_nothing_to_confirm_without_a_hold(world):
    session = AgentSession(world.client, world.tz, said="yes")
    await session.load()

    results, _ = await session.run_batch([_use("confirm_pending")])

    assert results[0]["is_error"]


async def test_suggestions_are_checked_against_each_other(world):
    session = await _session(world)

    results, _ = await session.run_batch([_use("propose_changes", allow_clash=True, changes=[
        {"tool": "create_event", "args": {"title": "Meetup A", "start": "2026-11-18T18:00", "end": "2026-11-18T20:00"}},
        {"tool": "create_event", "args": {"title": "Meetup B", "start": "2026-11-18T19:00", "end": "2026-11-18T21:00"}},
    ])])

    assert [r["status"] for r in session.results] == ["proposed", "proposed"]
    assert session.results[0]["reason"] is None
    assert "Meetup A" in (session.results[1]["reason"] or "")


async def test_a_suggestion_found_on_the_web_must_say_where_it_came_from(world):
    session = await _session(world)
    session.used_web = True

    results, _ = await session.run_batch([_use("propose_changes", changes=[
        {"tool": "create_event", "args": {"title": "DevFest", "start": "2026-11-21T10:00", "end": "2026-11-21T17:00"}},
        {"tool": "create_event", "args": {"title": "Meetup", "start": "2026-11-19T18:00", "end": "2026-11-19T20:00",
                                          "location": "Santa Monica", "link": "https://lu.ma/meetup"}},
    ])])

    assert "Not proposed" in results[0]["content"] and "link" in results[0]["content"]
    assert [r["action"]["event"]["title"] for r in session.results] == ["Meetup"]
    assert session.results[0]["action"]["event"]["description"] == "https://lu.ma/meetup"


async def test_proposals_change_nothing_until_applied(world):
    world.add("Dentist", 2, 9, 1)
    session = await _session(world)
    writes = len(world.service.write_log)
    dentist = next(e for e in session.events if e["summary"] == "Dentist")

    await session.run_batch([_use("propose_changes", changes=[
        {"tool": "update_event", "args": {"event_id": dentist["id"], "start": "2026-11-19T11:00"}},
        {"tool": "delete_event", "args": {"event_id": dentist["id"]}},
    ])])

    assert len(world.service.write_log) == writes
    assert [r["status"] for r in session.results] == ["proposed", "proposed"]
    assert session.results[0]["preview"]["start"].startswith("2026-11-19T11:00")


async def test_suggestions_must_fit_unless_offered_as_alternatives(world):
    world.add("LeetCode Grind", 2, 19, 1)
    session = await _session(world)

    results, _ = await session.run_batch([_use("propose_changes", changes=[
        {"tool": "create_event", "args": {"title": "Meetup", "start": "2026-11-18T18:30", "end": "2026-11-18T20:30"}},
        {"tool": "create_event", "args": {"title": "Talk", "start": "2026-11-19T18:30", "end": "2026-11-19T20:30"}},
    ])])

    assert "Doesn't fit" in results[0]["content"]
    assert [r["action"]["event"]["title"] for r in session.results] == ["Talk"]


async def test_relative_changes_are_worked_out_by_the_server(world):
    # Regression: "30 minutes longer" came back from the model as a shorter yoga.
    world.add("Yoga", 1, 7, 1, days="TU,TH")
    session = await _session(world)
    yoga = next(e for e in session.events if e["summary"] == "Yoga")

    results, _ = await session.run_batch([_use("update_event", event_id=yoga["id"], scope="series", extend_minutes=30)])

    assert "7 AM–8:30 AM" in results[0]["content"]
    ends = [e["end"]["dateTime"][11:16] for e in world.events(0, 14) if e["summary"] == "Yoga"]
    assert ends and set(ends) == {"08:30"}


async def test_an_hour_later_keeps_the_length(world):
    dentist = world.add("Dentist", 2, 9, 1)
    session = await _session(world)

    await session.run_batch([_use("update_event", event_id=dentist, shift_minutes=60)])

    assert _starts(world, "Dentist") == ["2026-11-18T10:00"]


async def test_a_relative_shift_applies_from_next_week_on_too(world):
    # Regression: shift_minutes was ignored on the "following" path.
    world.add("Standup", 0, 9.5, 0.25, days="MO,TU,WE,TH,FR")
    session = await _session(world)
    next_monday = next(e for e in session.events if e["summary"] == "Standup" and "2026-11-23" in e["start"]["dateTime"])

    results, _ = await session.run_batch([_use("update_event", event_id=next_monday["id"], scope="following",
                                               shift_minutes=30)])

    assert "10 AM–10:15 AM" in results[0]["content"]
    assert [s for s in _starts(world, "Standup", 0, 14) if s >= "2026-11-23"][0] == "2026-11-23T10:00"


async def test_every_change_carries_a_label_written_from_what_executed(world):
    dentist = world.add("Dentist", 2, 9, 1)
    session = await _session(world)

    await session.run_batch([
        _use("update_event", event_id=dentist, start="2026-11-19T11:00"),
        _use("create_event", title="Gym", start="2026-11-17T07:00", end="2026-11-17T08:00", repeat_days=["TU", "TH"]),
    ])

    assert [r["label"] for r in session.results] == [
        "Move 'Dentist' → Thu Nov 19, 11 AM–12 PM",
        "Add 'Gym' · Tue Nov 17, 7 AM–8 AM (weekly on Tue, Thu)",
    ]
