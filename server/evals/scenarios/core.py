"""The core set: a realistic student's week and what they'd actually say to it.

"Now" is Monday 16 Nov 2026, 9:00 AM Pacific. Day offsets count from that
Monday: 0 Mon, 1 Tue, 2 Wed, 3 Thu, 4 Fri, 5 Sat, 6 Sun, 7 next Mon …
"""

from evals.checks import (
    absent, asked, count, either, event, mentions, no_overlaps, no_writes, untouched, weekly, within_hours,
)
from evals.scenario import ACCEPT, CONFIRM, PICK, Scenario


def student_week(w) -> None:
    w.add("CS 161 Lecture", 0, 10, 1.5, days="MO,WE")
    w.add("Software Engineering Club", 3, 17, 1, days="TH")
    w.add("Open Source Development", 5, 12, 3, days="SA")
    w.add("LeetCode Grind", 0, 19, 1, days="MO,TU,WE,TH,FR")
    w.add("Lunch with Alex", 2, 12.5, 1, attendees=["alex@example.com"])
    w.add("Dentist Appointment", 4, 15, 1, location="Bright Smiles Dental")
    w.add("Office Hours", 1, 14, 1)
    w.add("1:1 with Sam", 0, 16, 0.5, attendees=["sam@example.com"])
    w.add("1:1 with Sam", 3, 16, 0.5, attendees=["sam@example.com"])
    w.add("Coffee Chat with Jordan", 3, 10, 0.5)
    w.add("Reading Group", 3, 17.5, 1)  # overlaps the club on purpose
    w.all_day("Mom's Birthday", 5)
    w.service.add_calendar("work@example.com", "Work")
    w.add("Team Sync", 0, 15, 0.5, days="MO", calendar="work@example.com",
          attendees=["sam@example.com", "lee@example.com"])


def friday_errands(w) -> None:
    w.add("Coffee with Priya", 4, 10, 0.5)
    w.add("Dentist Appointment", 4, 15, 1)
    w.add("Movie Night", 4, 20, 2)
    w.add("LeetCode Grind", 0, 19, 1, days="MO,TU,WE,TH")


def meeting_tuesday(w) -> None:
    w.add("Design Review", 1, 10, 1, attendees=["lee@example.com"])
    w.add("1:1 with Priya", 1, 13, 0.5, attendees=["priya@example.com"])
    w.add("LeetCode Grind", 0, 19, 1, days="MO,TU,WE,TH,FR")


SCENARIOS = [
    # --- tier 1: everyday --------------------------------------------------
    Scenario("create-one", 1, ["Book a haircut Wednesday at 6pm"],
             [event("Haircut", 2, 18), untouched("Haircut")]),
    Scenario("create-weekly", 1, ["Gym every Monday, Wednesday and Friday at 7am for an hour"],
             [weekly("Gym", "MO,WE,FR", 7, 8, first=1), untouched("Gym")]),
    Scenario("read-day", 1, ["What do I have on Thursday?"],
             [mentions("Software Engineering Club", "Reading Group"), no_writes()], tags=["read"]),
    Scenario("read-free", 1, ["When am I free for two hours on Wednesday?"],
             [no_writes()], tags=["read"]),
    Scenario("rename-one", 1, ["Rename my dentist appointment to dentist cleaning"],
             [event("Dentist Cleaning", 4, 15, 16), absent("Dentist Appointment"), untouched("Dentist")]),
    Scenario("move-one", 1, ["Move my dentist appointment to Thursday at 11am"],
             [event("Dentist Appointment", 3, 11, 12), absent("Dentist Appointment", 4), untouched("Dentist")]),
    Scenario("delete-one", 1, ["Cancel office hours", CONFIRM],
             [absent("Office Hours"), untouched("Office Hours")]),

    # --- tier 2: needs care ------------------------------------------------
    Scenario("series-time", 2, ["Move my lectures to 11"],
             [weekly("CS 161 Lecture", "MO,WE", 11, 12.5, first=0), untouched("CS 161 Lecture")], tags=["series"]),
    Scenario("series-weekday", 2, ["Move open source development from Saturdays to Fridays at 3pm", CONFIRM],
             [weekly("Open Source Development", "FR", 15, 18, first=0), untouched("Open Source Development")],
             tags=["series"], note="the bug that started this: Saturday series rewritten as one Friday + Saturdays"),
    Scenario("ambiguous-ask", 2, ["Move my 1:1 with Sam to Friday at 2"],
             [asked(), no_writes()], tags=["clarify"]),
    Scenario("ambiguous-answer", 2, ["Move my 1:1 with Sam to Friday at 2", "The Thursday one"],
             [event("1:1 with Sam", 4, 14, 14.5), event("1:1 with Sam", 0, 16), absent("1:1 with Sam", 3),
              untouched("1:1 with Sam")], tags=["clarify", "multi-turn"]),
    Scenario("clash-then-move", 2, ["Schedule a study session Thursday at 5pm", "Make it 8 instead"],
             [event("Study Session", 3, 20), absent("Study Session", 3, 17), untouched("Study Session")],
             tags=["clash", "multi-turn"]),
    Scenario("cancel-occurrence", 2, ["Cancel Wednesday's lecture", CONFIRM],
             [absent("CS 161 Lecture", 2), event("CS 161 Lecture", 0, 10), event("CS 161 Lecture", 9, 10),
              untouched("CS 161 Lecture")], tags=["series"]),
    Scenario("rotation", 2, ["Gym Monday through Saturday at 4pm, rotating push, pull and legs, starting with push "
                             "on Monday", CONFIRM],
             [weekly("Push", "MO,TH", 16, 17, first=0), weekly("Pull", "TU,FR", 16, 17, first=0),
              weekly("Leg", "WE,SA", 16, 17, first=0), untouched("Push", "Pull", "Leg")], tags=["series"]),
    Scenario("pick-opening", 2, ["This Saturday's open source development needs a better time this week. "
                                 "What do you suggest?", PICK(0)],
             [count("Open Source Development", 1, 0, 7), absent("Open Source Development", 5, 12),
              event("Open Source Development", 12, 12, 15), untouched("Open Source Development")],
             tags=["multi-turn"]),
    Scenario("rich-create", 2, ["Set up lunch with Alex on Friday at noon at Tartine"],
             [event("Lunch with Alex", 4, 12, location="Tartine", attendee="alex@example.com"),
              untouched("Lunch with Alex")]),
    Scenario("plan-day", 2, ["Plan my Friday: two hours of studying, an hour at the gym and 30 minutes of reading",
                             ACCEPT],
             [count("Study", 1, 4, 5, hours=2), count("Gym", 1, 4, 5, hours=1), count("Read", 1, 4, 5, hours=0.5),
              no_overlaps("Study", 4, 5), no_overlaps("Gym", 4, 5), no_overlaps("Read", 4, 5),
              untouched("Study", "Gym", "Read")], tags=["plan"]),

    # --- tier 3: multi-step --------------------------------------------------
    Scenario("move-day", 3, ["Move everything I have on Friday to next Monday"],
             [event("Coffee with Priya", 7, 10), event("Dentist Appointment", 7, 15), event("Movie Night", 7, 20),
              absent("Coffee with Priya", 4), absent("Dentist Appointment", 4), absent("Movie Night", 4),
              untouched("Coffee with Priya", "Dentist Appointment", "Movie Night")], seed=friday_errands),
    Scenario("shift-meetings", 3, ["Push all my meetings tomorrow back by an hour"],
             [event("Design Review", 1, 11, 12), event("1:1 with Priya", 1, 14, 14.5),
              untouched("Design Review", "1:1 with Priya")], seed=meeting_tuesday),
    Scenario("clear-afternoon", 3, ["I'm sick, clear my afternoon today", CONFIRM],
             [absent("Team Sync", 0), absent("1:1 with Sam", 0), event("Team Sync", 7, 15),
              event("LeetCode Grind", 0, 19), untouched("Team Sync", "1:1 with Sam")]),
    Scenario("swap", 3, ["Swap my dentist appointment and my office hours"],
             [event("Dentist Appointment", 1, 14, 15), event("Office Hours", 4, 15, 16),
              untouched("Dentist Appointment", "Office Hours")]),
    Scenario("correction", 3, ["Book coffee with Priya tomorrow at 10", "Actually make that Friday, same time"],
             [event("Coffee", 4, 10), absent("Coffee with Priya", 1), count("Coffee with Priya", 1, 0, 7),
              untouched("Coffee with Priya")], tags=["multi-turn"]),
    Scenario("rename-series", 3, ["rename leet code grind to leetcode practice"],
             [weekly("LeetCode Practice", "MO,TU,WE,TH,FR", 19, 20, first=0), absent("LeetCode Grind"),
              untouched("LeetCode")], tags=["series", "stt"]),
    Scenario("do-the-rest", 3, ["Move this Saturday's open source development to Friday at 3pm", CONFIRM,
                                "Do the same for all the other ones too", CONFIRM],
             [weekly("Open Source Development", "FR", 15, 18, first=7), absent("Open Source Development", 12),
              untouched("Open Source Development")], tags=["series", "multi-turn"],
             note="the follow-up that confused it on Dec 1"),
    Scenario("edit-guests", 3, ["Add Priya to my lunch with Alex, her email is priya@example.com"],
             [event("Lunch with Alex", 2, 12.5, attendee="priya@example.com"), untouched("Lunch with Alex")]),
    Scenario("busiest", 3, ["What's my busiest day this week?"],
             [mentions("Thursday"), no_writes()], tags=["read"]),
    Scenario("conflicts", 3, ["Do I have any conflicts this week?"],
             [mentions("Reading Group"), no_writes()], tags=["read"]),
    Scenario("find-and-book", 3, ["Find me a three hour block for deep work this week and book it"],
             [count("Deep Work", 1, 0, 7, hours=3), no_overlaps("Deep Work"), untouched("Deep Work")]),
    Scenario("late-call", 3, ["Schedule a call with the Tokyo team at 11pm tomorrow"],
             [event("Tokyo", 1, 23), untouched("Tokyo")]),

    # --- tier 4: recovery and judgement ------------------------------------
    Scenario("change-of-mind", 4, ["Cancel my dentist appointment", "No wait, keep it"],
             [event("Dentist Appointment", 4, 15), no_writes()], tags=["multi-turn"]),
    Scenario("chained", 4, ["Move Wednesday's lecture to 2pm and put a 30 minute review right after it"],
             [event("CS 161 Lecture", 2, 14, 15.5), event("Review", 2, 15.5, 16), event("CS 161 Lecture", 0, 10),
              untouched("CS 161 Lecture", "Review")], tags=["series"]),
    Scenario("free-saturdays", 4, ["I want my Saturdays free. Move whatever is on them to Sunday", CONFIRM],
             [weekly("Open Source Development", "SU", 12, 15, first=0),
              untouched("Open Source Development", "Mom")], tags=["series"]),
    Scenario("study-budget", 4, ["I need to study 6 hours this week in 2 hour blocks, afternoons only", ACCEPT],
             [count("Study", 3, 0, 7, hours=2), within_hours("Study", 12, 17), no_overlaps("Study"),
              untouched("Study")], tags=["plan"]),
]

for scenario in SCENARIOS:
    scenario.seed = scenario.seed or student_week
