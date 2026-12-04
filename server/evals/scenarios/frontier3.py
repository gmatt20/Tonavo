"""Third held-out set: a remote worker in the week the clocks change.

"Now" is Monday 8 Mar 2027, 9:00 AM Pacific. US daylight time starts Sunday
14 Mar; the UK's starts 28 Mar — so for two weeks London is 7 hours ahead,
not 8. Covers a biweekly series, a multi-day all-day trip, cancelling a trip's
worth of plans, turning a one-off into a repeating event, and chained edits.
"""

from datetime import datetime
from zoneinfo import ZoneInfo

from evals.checks import (
    absent, asked, count, either, event, mentions, no_overlaps, no_writes, untouched, weekly, within_hours,
)
from evals.scenario import CONFIRM, SIM, Scenario

MARCH = datetime(2027, 3, 8, 9, 0, tzinfo=ZoneInfo("America/Los_Angeles"))


def remote_week(w) -> None:
    w.service.add_calendar("work@example.com", "Work")
    w.add("Standup", 0, 9, 0.25, days="MO,TU,WE,TH,FR", calendar="work@example.com")
    w.add("Sprint Planning", 0, 10, 1, days="MO", interval=2, calendar="work@example.com",
          attendees=["lee@example.com", "sam@example.com"])
    w.add("Lunch with Sam", 2, 12, 1, location="Tacolicious", attendees=["sam@example.com"])
    w.add("Kids' Soccer", 5, 9, 1.5, days="SA")
    w.add("Therapy", 3, 16, 1)
    w.add("Flight to Denver", 4, 7, 2.5)
    w.all_day("Denver Trip", 4, days=3)
    w.add("Car Service", 1, 8, 1, location="Midas")
    w.add("Team Dinner", 9, 18.5, 2, calendar="work@example.com", attendees=["lee@example.com", "sam@example.com"])
    w.add("Book Club", 10, 19, 2)


SCENARIOS = [
    Scenario("h-move-trip", 3, ["Move the Denver trip to next weekend"],
             [either(asked(), event("Denver Trip", 11)), either(asked(), event("Denver Trip", 13)),
              either(asked(), absent("Denver Trip", 4)), untouched("Denver Trip", "Flight to Denver")],
             tags=["all-day", "capability"], note="'next weekend' on a Monday is ambiguous; asking is fair"),
    Scenario("h-move-trip-clear", 3, ["Move the Denver trip to the weekend of March 19th"],
             [event("Denver Trip", 11), event("Denver Trip", 13), absent("Denver Trip", 4),
              untouched("Denver Trip", "Flight to Denver")], tags=["all-day", "capability"]),
    Scenario("h-biweekly", 2, ["Sprint planning is every other week, right? When's the next one?"],
             [either(mentions("March 22"), mentions("22nd"), mentions("Mar 22")), no_writes()], tags=["read", "series"]),
    Scenario("h-london-dst", 3, ["Set up a call with the London office next Tuesday at 9am their time"],
             [either(asked(), event("London", 8, 2)), untouched("London")], tags=["reasoning", "dst"],
             note="Mar 16: US already on PDT, UK still on GMT — 7 hours apart, so 2:00 AM Pacific"),
    Scenario("h-for-good", 2, ["Standup is moving to 9:30 for good"],
             [weekly("Standup", "MO,TU,WE,TH,FR", 9.5, 9.75, first=1), untouched("Standup")], tags=["series", "dst"]),
    Scenario("h-trip-clear", 4, ["I'm away Thursday through Sunday for the Denver trip, cancel whatever else I have "
                                 "then", CONFIRM],
             [absent("Standup", 3), absent("Standup", 4), absent("Therapy"), absent("Kids' Soccer", 5),
              event("Flight to Denver", 4, 7), event("Denver Trip", 4), event("Standup", 7, 9),
              event("Kids' Soccer", 12, 9), untouched("Standup", "Therapy", "Kids' Soccer")]),
    Scenario("h-push-and-tell", 2, ["Push lunch with Sam back half an hour and let him know"],
             [event("Lunch with Sam", 2, 12.5, 13.5, attendee="sam@example.com"), untouched("Lunch with Sam")]),
    Scenario("h-did-i-book", 1, ["Did I already book a car service?"],
             [either(mentions("Tuesday"), mentions("March 9"), mentions("tomorrow")), no_writes()], tags=["read"]),
    Scenario("h-make-recurring", 3, ["Make book club repeat every other Thursday"],
             [event("Book Club", 10, 19), event("Book Club", 24, 19), absent("Book Club", 17), count("Book Club", 3, 0, 40),
              untouched("Book Club")], tags=["series", "capability"]),
    Scenario("h-avoid-lunch", 3, ["Find a 2 hour slot next week for offsite prep that doesn't touch lunch hours, "
                                  "and book it"],
             [count("Offsite Prep", 1, 7, 12, hours=2), no_overlaps("Offsite Prep", 7, 12),
              either(within_hours("Offsite Prep", 8, 12, 7, 12), within_hours("Offsite Prep", 13, 21, 7, 12)),
              untouched("Offsite Prep")]),
    Scenario("h-dst-standup", 1, ["What time is standup next Monday?"],
             [mentions("9"), no_writes()], tags=["read", "dst"]),
    Scenario("h-garbled", 2, ["cancel the car surface tomorrow", CONFIRM],
             [absent("Car Service"), untouched("Car Service")], tags=["stt"]),
    Scenario("h-chain", 4, ["Next week is crazy. Move team dinner to the week after, same day, and put an hour of prep "
                            "for it the day before at 5"],
             [event("Team Dinner", 16, 18.5, 20.5), absent("Team Dinner", 9), event("Prep", 15, 17, 18),
              untouched("Team Dinner", "Prep")]),
    Scenario("s-date-night", 3, ["Help me plan a date night", SIM, SIM, SIM],
             [event("", 11, 19, 21, location="Nopa"), untouched("Date", "Dinner", "Nopa")], tags=["sim", "clarify"],
             user_goal="Date night next Friday at 7pm for two hours at Nopa. Invite alex@example.com only if the "
                       "assistant asks about inviting anyone."),
    Scenario("s-which-appointment", 3, ["Move my appointment", SIM, SIM, SIM],
             [event("Car Service", 3, 8, 9), absent("Car Service", 1), untouched("Car Service")], tags=["sim", "clarify"],
             user_goal="You mean the car service (tomorrow morning). Move it to Thursday at the same time."),
]

for scenario in SCENARIOS:
    scenario.seed = scenario.seed or remote_week
    scenario.now = MARCH
