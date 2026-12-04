"""Held-out: suggestions. Written with the proposal mechanism, before tuning it.

"What do you suggest" must come back as proposed changes the user can see and
apply — nothing written until they agree — not as a paragraph.
"""

from evals.checks import (
    absent, count, day_clear_of_overlaps, event, no_writes, offered_options, proposed, untouched,
)
from evals.scenario import APPLY, CONFIRM, Scenario


def packed_friday(w) -> None:
    w.add("LeetCode Grind", 0, 10, 2, days="MO,TU,WE,TH,FR")
    w.add("Lunch", 4, 12, 1)
    w.add("Mock Technical Interview", 4, 13, 1)
    w.add("Internship Applications", 4, 13.5, 1.5)   # overlaps the interview
    w.add("Open Source Development", 4, 15, 2)
    w.add("Study: System Design", 4, 16.5, 1.5)     # overlaps open source
    w.add("Dentist", 2, 9, 1)
    w.add("Office Hours", 1, 14, 1)
    w.add("Gym", 1, 7, 1)


SCENARIOS = [
    Scenario("p-reorganize", 3, ["My Friday is a mess, what do you suggest? The mock interview has to stay where it is.",
                                 APPLY],
             [proposed(0), event("Mock Technical Interview", 4, 13, 14), day_clear_of_overlaps(4),
              count("Internship Applications", 1, 0, 7), count("Study: System Design", 1, 0, 7),
              untouched("Internship Applications", "Open Source Development", "Study", "Lunch")],
             tags=["suggest"]),
    Scenario("p-yes-by-voice", 3, ["What do you suggest for fitting two gym sessions into the rest of this week?",
                                   "Yes, do that"],
             [proposed(0), count("Gym", 3, 0, 7), untouched("Gym")], tags=["suggest", "multi-turn"]),
    Scenario("p-decline", 3, ["Any ideas for moving the dentist somewhere better?", "Nah, leave it"],
             [offered_options(0), event("Dentist", 2, 9, 10), no_writes()], tags=["suggest"]),
    Scenario("p-should-i", 2, ["Should I move office hours to Thursday?"],
             [no_writes(), event("Office Hours", 1, 14)], tags=["suggest", "read"]),
    Scenario("p-direct-still-direct", 2, ["Move office hours to Thursday at 2"],
             [event("Office Hours", 3, 14, 15), absent("Office Hours", 1), untouched("Office Hours")],
             tags=["suggest"], note="a plain instruction must still just happen, not become a proposal"),
]

for scenario in SCENARIOS:
    scenario.seed = scenario.seed or packed_friday
