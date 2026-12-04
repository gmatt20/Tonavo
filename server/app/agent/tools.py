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
            "color_id": {"type": "string", "description": "Google color '1'-'11', only if asked"},
            "link": {"type": "string", "description": "The page it came from, when you found it on the web"}},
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
            "start": _TIME, "end": _TIME,
            "shift_minutes": {"type": "integer", "description": "Move by this much (60 = an hour later, -30 = "
                                                                "half an hour earlier); keeps the length"},
            "extend_minutes": {"type": "integer", "description": "Make it this much longer (negative = shorter)"},
            "title": {"type": "string"},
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
    "description": "Your reply — always finish by calling this. `headline` is what the user sees at a glance: one "
                   "short sentence, under 12 words, saying what happened or the answer. `details` is optional, for "
                   "anything longer (options, reasoning, a list), shown only when they open the app. Call it in the "
                   "same message as changes you're sure of, worded as if they succeeded; if any doesn't go through, "
                   "you'll be asked to reply again.",
    "input_schema": {"type": "object", "properties": {
        "headline": {"type": "string"},
        "details": {"type": "string"}},
        "required": ["headline"]},
})
TOOLS.append({
    "name": "propose_changes",
    "description": "Suggest changes without making them — when the user asks what you suggest, wants options, or "
                   "asks you to reorganize something. Each change is a create_event, update_event or delete_event "
                   "call (tool + args, exactly as you would call it). The user sees them on the calendar and applies "
                   "the ones they want.",
    "input_schema": {"type": "object", "properties": {"changes": {"type": "array", "items": {
        "type": "object", "properties": {
            "tool": {"type": "string", "enum": ["create_event", "update_event", "delete_event"]},
            "args": {"type": "object"}},
        "required": ["tool", "args"]}},
        "allow_clash": {"type": "boolean", "description": "Suggest changes even where they overlap the calendar or "
                                                           "each other — only when offering alternatives to choose from"}},
        "required": ["changes"]},
})
TOOLS.append({
    "name": "confirm_pending",
    "description": "When your previous reply held changes for confirmation or proposed changes, and the user now "
                   "says yes out loud, apply exactly those. Only works on the user's own yes; otherwise ask them "
                   "to confirm.",
    "input_schema": {"type": "object", "properties": {}},
})
TOOLS.append({
    "name": "remember",
    "description": "Keep a lasting fact about the user (an interest, their work, where they live, how they like "
                   "their days) so later requests can use it. One short fact per call.",
    "input_schema": {"type": "object", "properties": {"fact": {"type": "string"}}, "required": ["fact"]},
})
TOOLS.append({
    "name": "forget",
    "description": "Drop something you were keeping about the user, when they say it's wrong or no longer true.",
    "input_schema": {"type": "object", "properties": {"fact": {"type": "string"}}, "required": ["fact"]},
})
TOOLS.append({
    "name": "undo_change",
    "description": "Reverse an earlier change from this conversation, by its id (c1, c2 …) as listed under "
                   "'What happened'. Restores exactly what was there, details included.",
    "input_schema": {"type": "object", "properties": {"change_id": {"type": "string"}}, "required": ["change_id"]},
})
TOOLS[-1]["cache_control"] = {"type": "ephemeral"}


def web_tools(tz: str, search_uses: int, fetch_uses: int) -> list[dict]:
    """Anthropic's server-side search and fetch: they run inside the API call.

    Basic versions on purpose: the dynamic-filtering ones run code first, which
    adds time to every search, and Haiku's token prices make that saving small.
    """
    return [
        {"type": "web_search_20250305", "name": "web_search", "max_uses": search_uses,
         "user_location": {"type": "approximate", "timezone": tz}},
        {"type": "web_fetch_20250910", "name": "web_fetch", "max_uses": fetch_uses, "max_content_tokens": 6000,
         "cache_control": {"type": "ephemeral"}},
    ]
