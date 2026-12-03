"""The agent's tools, as the model sees them.

Times are local wall-clock strings ("2026-11-20T15:00") in the user's zone:
the model reads them straight off the agenda and never handles offsets.
Every write goes through the same validator, apply and undo path as the
one-shot pipeline, so a clash or a delete is held for the user exactly as
before — the agent cannot talk its way past it.
"""

_TIME = {"type": "string", "description": "Local time, YYYY-MM-DDTHH:MM"}
_DATE = {"type": "string", "description": "Local date, YYYY-MM-DD"}
_DAYS = {"type": "array", "items": {"type": "string", "enum": ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]}}
_SCOPE = {"type": "string", "enum": ["this", "following", "series"],
          "description": "For a repeating event: 'this' = this occurrence only, 'following' = this one and all "
                         "after it, 'series' = every occurrence. Ignored for one-off events."}

TOOLS = [
    {
        "name": "search_events",
        "description": "Find events by title words (spelling-tolerant) and/or a date range. Use it to look "
                       "beyond the agenda you were given, or to find every match for a name before acting.",
        "input_schema": {"type": "object", "properties": {
            "query": {"type": "string", "description": "Title words; empty for everything in the range"},
            "start_date": _DATE, "end_date": _DATE}},
    },
    {
        "name": "get_event",
        "description": "Full details of one event or series: guests, location, notes, its repeat rule and "
                       "upcoming dates.",
        "input_schema": {"type": "object", "properties": {"event_id": {"type": "string"}},
                         "required": ["event_id"]},
    },
    {
        "name": "find_free_time",
        "description": "Real open stretches long enough for `duration_minutes`. The openings are also shown "
                       "to the user to tap.",
        "input_schema": {"type": "object", "properties": {
            "start_date": _DATE, "end_date": _DATE,
            "duration_minutes": {"type": "integer"},
            "earliest": {"type": "string", "description": "HH:MM, default 08:00"},
            "latest": {"type": "string", "description": "HH:MM, default 21:00"}},
            "required": ["start_date", "end_date", "duration_minutes"]},
    },
    {
        "name": "create_event",
        "description": "Add an event. With repeat_days it repeats weekly on those days, starting on `start`'s "
                       "date (which should be one of them).",
        "input_schema": {"type": "object", "properties": {
            "title": {"type": "string"}, "start": _TIME, "end": _TIME,
            "repeat_days": _DAYS,
            "repeat_interval": {"type": "integer", "description": "2 for every other week, 3 for every third…"},
            "repeat_count": {"type": "integer", "description": "Total occurrences — only if the user says when it ends"},
            "repeat_until": {"type": "string", "description": "Last date, YYYY-MM-DD — only if the user says when it ends"},
            "location": {"type": "string"}, "notes": {"type": "string"},
            "guests": {"type": "array", "items": {"type": "string"}, "description": "Email addresses"},
            "color_id": {"type": "string", "description": "Google color '1'-'11', only if asked"}},
            "required": ["title", "start", "end"]},
    },
    {
        "name": "update_event",
        "description": "Change an event: move it (start, and end only if the length changes; for an all-day "
                       "event give the new first day as YYYY-MM-DD and it keeps its number of days), rename it, edit location, notes or guests, change which weekdays or how "
                       "often a series repeats, or make a one-off repeat. Moving a series to another weekday with "
                       "scope 'series' moves every occurrence.",
        "input_schema": {"type": "object", "properties": {
            "event_id": {"type": "string"}, "scope": _SCOPE,
            "start": _TIME, "end": _TIME, "title": {"type": "string"},
            "location": {"type": "string"}, "notes": {"type": "string"},
            "add_guests": {"type": "array", "items": {"type": "string"}},
            "remove_guests": {"type": "array", "items": {"type": "string"}},
            "repeat_days": _DAYS,
            "repeat_interval": {"type": "integer", "description": "2 for every other week; also makes a one-off repeat"},
            "color_id": {"type": "string"}},
            "required": ["event_id"]},
    },
    {
        "name": "delete_event",
        "description": "Remove an event, one occurrence, or a whole series. The user is always asked to "
                       "confirm before anything is deleted.",
        "input_schema": {"type": "object", "properties": {"event_id": {"type": "string"}, "scope": _SCOPE},
                         "required": ["event_id"]},
    },
    {
        "name": "propose_plan",
        "description": "When the user leaves the times to you (\"fit in three gym sessions\", \"plan my "
                       "Friday\"), let the planner place blocks in real free time. Nothing is booked: the "
                       "user reviews the blocks on screen and accepts them.",
        "input_schema": {"type": "object", "properties": {
            "start_date": _DATE, "end_date": _DATE,
            "goals": {"type": "array", "items": {"type": "object", "properties": {
                "title": {"type": "string"},
                "count": {"type": "integer", "description": "How many blocks"},
                "duration_minutes": {"type": "integer"},
                "time_of_day": {"type": "string", "enum": ["morning", "afternoon", "evening", "any"]},
                "earliest": {"type": "string", "description": "HH:MM, an explicit window start (wins over time_of_day)"},
                "latest": {"type": "string", "description": "HH:MM, an explicit window end"},
                "days": _DAYS},
                "required": ["title"]}},
            "keep_free": {"type": "array", "items": {"type": "object", "properties": {
                "start": _TIME, "end": _TIME}, "required": ["start", "end"]}}},
            "required": ["start_date", "end_date", "goals"]},
    },
]
TOOLS.append({
    "name": "say",
    "description": "Your spoken reply. Call it in the same message as changes you're sure of, worded as if they "
                   "succeeded; if any doesn't go through, you'll be asked to reply again. Otherwise just answer "
                   "in plain text.",
    "input_schema": {"type": "object", "properties": {"text": {"type": "string"}}, "required": ["text"]},
})
TOOLS.append({
    "name": "confirm_pending",
    "description": "When your previous reply held changes for confirmation and the user now says yes out loud, "
                   "apply exactly those. Only works on the user's own yes; otherwise ask them to confirm.",
    "input_schema": {"type": "object", "properties": {}},
})
TOOLS.append({
    "name": "undo_change",
    "description": "Reverse an earlier change from this conversation, by its id (c1, c2 …) as listed under "
                   "'What happened'. Restores exactly what was there, details included.",
    "input_schema": {"type": "object", "properties": {"change_id": {"type": "string"}}, "required": ["change_id"]},
})
TOOLS[-1]["cache_control"] = {"type": "ephemeral"}
