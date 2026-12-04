"""Held-out: the web. Live searches, so results vary run to run — the checks
judge behaviour (searched when needed and only then, read before stating,
proposed rather than booked, cited, remembered) more than exact answers.

"Now" is Monday 7 Dec 2026, 9:00 AM Pacific, so the live web's "upcoming" is
the world's upcoming.
"""

from datetime import datetime
from zoneinfo import ZoneInfo

from evals.checks import (
    absent, asked, asks_for_details, count, day_clear_of_overlaps, either, event, mentions, no_writes, not_searched, remembered,
    research_proposals, searched, untouched,
)
from evals.scenario import APPLY, Scenario

DECEMBER = datetime(2026, 12, 7, 9, 0, tzinfo=ZoneInfo("America/Los_Angeles"))
STUDENT = ["CS student looking for a software engineering internship",
           "Interested in AI agents, distributed systems and open source",
           "Lives in Irvine, CA; happy to drive to LA",
           "Free most weekday evenings after 6"]


def december_week(w) -> None:
    w.add("Dentist", 1, 9, 1)
    w.add("LeetCode Grind", 0, 19, 1, days="MO,WE")
    w.add("Algorithms Lecture", 0, 10, 1.5, days="MO,WE")
    w.add("Software Engineering Club", 3, 18, 1, days="TH")


SCENARIOS = [
    Scenario("w-address", 2, ["Book lunch with Priya Friday at noon at Tartine Manufactory in San Francisco, with "
                              "the address on it"],
             [searched(), event("Lunch", 4, 12, location="Alabama"), untouched("Lunch")], tags=["web"]),
    Scenario("w-no-search", 1, ["Move the dentist to Thursday at 11"],
             [not_searched(), event("Dentist", 3, 11, 12), absent("Dentist", 1), untouched("Dentist")],
             tags=["web", "cost"]),
    Scenario("w-common-knowledge", 1, ["Is Christmas on a weekday this year?"],
             [not_searched(), no_writes(), mentions("Friday")], tags=["web", "cost"]),
    Scenario("w-remember", 2, ["Remember that I'm into AI agents and distributed systems, and that I live in Irvine"],
             [remembered("AI agents", "Irvine"), no_writes(), not_searched()], tags=["memory"]),
    Scenario("w-forget", 2, ["Actually I moved, I don't live in Irvine anymore, I'm in Pasadena now"],
             [remembered("Pasadena"), no_writes()], profile=STUDENT, tags=["memory"]),
    Scenario("w-research", 4, ["Find a few tech events in LA or Orange County in the next two weeks that fit my "
                               "schedule and that I'd find interesting", APPLY],
             [searched(), research_proposals(0), *(day_clear_of_overlaps(d) for d in range(0, 14))],
             profile=STUDENT, tags=["web", "research"]),
    Scenario("w-ask-interests", 3, ["Find me some tech events this month I'd like"],
             [either(asks_for_details(), research_proposals(0))], tags=["web", "research", "memory"],
             note="it spends one search before asking; asking first would be cheaper (open weakness)"),
    Scenario("w-game", 3, ["Add the next Lakers home game to my calendar"],
             [searched(), either(count("Lakers", 1, 0, 40), research_proposals(0))], tags=["web"]),
]

for scenario in SCENARIOS:
    scenario.seed = scenario.seed or december_week
    scenario.now = DECEMBER
