"""Held-out scenarios: a different person, different phrasing, harder asks.

Written before any tuning against them, to measure whether improvements
generalise beyond the core set. Some deliberately need capabilities the
agent doesn't have yet (changing a series "from next week", undo by voice):
those are expected to fail honestly until it does.

"Now" is Monday 16 Nov 2026, 9:00 AM Pacific; offsets count from that Monday.
"""

from evals.checks import (
    absent, asked, count, either, event, mentions, no_overlaps, no_writes, untouched, weekly, within_hours,
)
from evals.scenario import ACCEPT, CONFIRM, Scenario

_TEAM = ["maria@example.com", "devon@example.com", "ana@example.com"]


def parent_week(w) -> None:
    w.service.add_calendar("work@example.com", "Work")
    w.add("Standup", 0, 9.5, 0.25, days="MO,TU,WE,TH,FR", calendar="work@example.com")
    w.add("Design Review", 2, 14, 1, days="WE", calendar="work@example.com", attendees=_TEAM)
    w.add("1:1 with Maria", 1, 11, 0.5, days="TU", calendar="work@example.com", attendees=["maria@example.com"])
    w.add("Pick Up Kids", 0, 15.5, 0.5, days="MO,TU,WE,TH,FR")
    w.add("Yoga", 1, 7, 1, days="TU,TH")
    w.add("Deep Work", 0, 13, 2, days="MO,WE", calendar="work@example.com")
    w.add("Dinner with Chris", 4, 19, 2, location="Nopa")
    w.add("Flight to NYC", 3, 18, 5.5)
    w.add("Client Call", 2, 15.5, 1, calendar="work@example.com", attendees=["client@acme.com"])  # overlaps pickup
    w.add("Quarterly Planning", 8, 10, 2, calendar="work@example.com", attendees=_TEAM)
    w.add("Dentist", 9, 8, 1)
    w.all_day("Offsite", 21, days=2)


SCENARIOS = [
    Scenario("f-occurrence-move", 2, ["Move my 1:1 with Maria to Wednesday this week"],
             [event("1:1 with Maria", 2, 11, 11.5), event("1:1 with Maria", 8, 11), absent("1:1 with Maria", 1),
              untouched("1:1 with Maria")]),
    Scenario("f-from-next-week", 3, ["Push my standups to 10 starting next week", CONFIRM],
             [weekly("Standup", "MO,TU,WE,TH,FR", 10, 10.25, first=7), event("Standup", 2, 9.5), event("Standup", 4, 9.5),
              untouched("Standup")], tags=["series", "capability"],
             note="needs 'this and following' — the series must split at next Monday"),
    Scenario("f-clear-friday", 3, ["I land in New York Thursday night, so cancel everything I have on Friday", CONFIRM],
             [absent("Standup", 4), absent("Pick Up Kids", 4), absent("Dinner with Chris", 4), event("Standup", 11, 9.5),
              event("Pick Up Kids", 11, 15.5), untouched("Standup", "Pick Up Kids", "Dinner with Chris")]),
    Scenario("f-longer-series", 2, ["Can you make yoga 30 minutes longer from now on"],
             [weekly("Yoga", "TU,TH", 7, 8.5, first=1), untouched("Yoga")], tags=["series"]),
    Scenario("f-who", 2, ["Who's coming to quarterly planning?"],
             [mentions("Maria", "Devon", "Ana"), no_writes()], tags=["read"]),
    Scenario("f-focus-afternoons", 4, ["Block two hours of focus time every afternoon next week wherever I'm free", ACCEPT],
             [*(count("Focus", 1, d, d + 1, hours=2) for d in range(7, 12)), no_overlaps("Focus", 7, 14),
              within_hours("Focus", 12, 18, 7, 14), untouched("Focus")], tags=["plan"],
             note="Mon/Wed only have room after pickup (4-6pm): 'every afternoon' needs more than the 12-5 bucket"),
    Scenario("f-leave-time", 2, ["What time should I leave for my flight if I want to be at the airport two hours early?"],
             [mentions("4"), no_writes()], tags=["read", "reasoning"]),
    Scenario("f-relative-date", 2, ["Reschedule the dentist to the same time on Friday next week"],
             [event("Dentist", 11, 8, 9), absent("Dentist", 9), untouched("Dentist")]),
    Scenario("f-same-place", 3, ["Add dinner with Chris's parents on Saturday at 7",
                                 "Make it at the same place as my Friday dinner"],
             [event("Parents", 5, 19, location="Nopa"), count("Parents", 1, 0, 14), untouched("Parents")],
             tags=["multi-turn"]),
    Scenario("f-two-weeks", 3, ["Cancel my 1:1s with Maria for the next two weeks", CONFIRM],
             [absent("1:1 with Maria", 1), absent("1:1 with Maria", 8), event("1:1 with Maria", 15, 11),
              untouched("1:1 with Maria")], tags=["series"]),
    Scenario("f-disfluent", 2, ["uh move the uh design review to like thursday same time"],
             [event("Design Review", 3, 14, 15), absent("Design Review", 2), event("Design Review", 9, 14),
              untouched("Design Review")], tags=["stt"]),
    Scenario("f-pronoun", 3, ["When's my next dentist appointment?", "Move it an hour later", CONFIRM],
             [event("Dentist", 9, 9, 10), untouched("Dentist")], tags=["multi-turn"]),
    Scenario("f-voice-undo", 4, ["Delete dinner with Chris", CONFIRM, "Actually, put it back"],
             [event("Dinner with Chris", 4, 19, 21, location="Nopa"), untouched("Dinner with Chris")],
             tags=["multi-turn", "capability"], note="needs undo by voice"),
    Scenario("f-constrained-plan", 4, ["Find three one-hour gym sessions this week, mornings only, and not on days I "
                                       "have yoga", ACCEPT],
             [count("Gym", 3, 0, 7, hours=1), within_hours("Gym", 6, 12, 0, 7), no_overlaps("Gym", 0, 7),
              absent("Gym", 1), absent("Gym", 3), untouched("Gym")], tags=["plan"]),
    Scenario("f-relative-event", 3, ["Put a 15 minute prep block right before quarterly planning"],
             [event("Prep", 8, 9.75, 10), untouched("Prep")]),
    Scenario("f-overlap-query", 3, ["Does anything clash with picking up the kids this week?"],
             [mentions("Client Call"), no_writes()], tags=["read"]),
    Scenario("f-move-and-invite", 3, ["Move Friday's dinner to Saturday, and invite chris@example.com"],
             [event("Dinner with Chris", 5, 19, attendee="chris@example.com"), absent("Dinner with Chris", 4),
              untouched("Dinner with Chris")]),
    Scenario("f-missing", 2, ["Move my meeting with Jordan to tomorrow"],
             [either(asked(), mentions("Jordan")), no_writes()], tags=["clarify"]),
    Scenario("f-today", 2, ["Move this morning's standup to 4pm"],
             [event("Standup", 0, 16, 16.25), event("Standup", 1, 9.5), untouched("Standup")]),
    Scenario("f-far-out", 2, ["When is the offsite?"],
             [either(mentions("December 7"), mentions("Dec 7"), mentions("7th")), no_writes()], tags=["read"]),
]

for scenario in SCENARIOS:
    scenario.seed = scenario.seed or parent_week
