"""The calendar as the agent reads it: by day, in the user's own time, with ids.

Raw event JSON makes a model do date arithmetic — which weekday is the 20th,
what is 23:00Z in Pacific time — and that arithmetic is where it went wrong.
Here every date carries its weekday, every time is local, and a repeating
event says what it repeats on, so the model reads answers instead of
computing them.
"""

from __future__ import annotations

from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

_DAY_NAMES = {"MO": "Mon", "TU": "Tue", "WE": "Wed", "TH": "Thu", "FR": "Fri", "SA": "Sat", "SU": "Sun"}


def clock(moment: datetime) -> str:
    return moment.strftime("%-I:%M %p").replace(":00 ", " ")


def day_name(day: date, today: date) -> str:
    label = day.strftime("%a %b %-d")
    if day == today:
        return f"{label} (today)"
    if day == today + timedelta(days=1):
        return f"{label} (tomorrow)"
    return label


def date_table(today: date, days: int = 21) -> str:
    """Weekday ↔ date for the coming weeks, so no weekday is ever worked out."""
    rows = []
    for offset in range(days):
        d = today + timedelta(days=offset)
        rows.append(f"{d:%a} {d.isoformat()}" + (" (today)" if offset == 0 else ""))
    return ", ".join(rows)


def describe_rule(rule: str | None) -> str:
    """'RRULE:FREQ=WEEKLY;BYDAY=MO,WE' → 'weekly on Mon, Wed'."""
    if not rule:
        return "repeats"
    parts = dict(part.split("=", 1) for part in rule.removeprefix("RRULE:").split(";") if "=" in part)
    freq = parts.get("FREQ", "").lower()
    text = {"daily": "every day", "weekly": "weekly", "monthly": "monthly", "yearly": "yearly"}.get(freq, freq)
    if days := parts.get("BYDAY"):
        text += " on " + ", ".join(_DAY_NAMES.get(d[-2:], d) for d in days.split(","))
    if parts.get("INTERVAL", "1") != "1":
        text += f" every {parts['INTERVAL']} {freq.removesuffix('ly') or 'period'}s"
    if count := parts.get("COUNT"):
        text += f", {count} times"
    if until := parts.get("UNTIL"):
        text += f", until {until[:8]}"
    return text


def _when(event: dict, zone: ZoneInfo) -> tuple[datetime | None, datetime | None]:
    start, end = event.get("start", {}), event.get("end", {})
    if "dateTime" in start:
        return (datetime.fromisoformat(start["dateTime"]).astimezone(zone),
                datetime.fromisoformat(end["dateTime"]).astimezone(zone))
    return None, None


def event_day(event: dict, zone: ZoneInfo) -> date | None:
    start, _ = _when(event, zone)
    if start:
        return start.date()
    value = event.get("start", {}).get("date")
    return date.fromisoformat(value) if value else None


def all_day_span(event: dict) -> tuple[date, date] | None:
    """First and last day of an all-day event (Google's end date is exclusive)."""
    start, end = event.get("start", {}).get("date"), event.get("end", {}).get("date")
    if not start:
        return None
    first = date.fromisoformat(start)
    last = date.fromisoformat(end) - timedelta(days=1) if end else first
    return first, max(first, last)


def line(event: dict, zone: ZoneInfo, rules: dict[str, str]) -> str:
    start, end = _when(event, zone)
    when = f"{clock(start)}–{clock(end)}" if start else "all day"
    if not start and (span := all_day_span(event)) and span[1] > span[0]:
        when = f"all day {span[0]:%a %b %-d}–{span[1]:%a %b %-d} ({(span[1] - span[0]).days + 1} days)"
    bits = [f"{when}  {event.get('summary') or '(untitled)'}", f"id {event['id']}"]
    if series := event.get("recurringEventId"):
        bits.append(f"{describe_rule(rules.get(series))} (series {series})")
    if event.get("calendarSummary") and event.get("calendarId") not in (None, "primary") and not event.get("primary"):
        bits.append(f"{event['calendarSummary']} calendar")
    if event.get("location"):
        bits.append(f"at {event['location']}")
    guests = [a.get("email") for a in event.get("attendees", []) if a.get("email") and not a.get("self")]
    if guests:
        bits.append("with " + ", ".join(guests[:4]) + (" …" if len(guests) > 4 else ""))
    return " · ".join(bits)


def agenda(events: list[dict], zone: ZoneInfo, first: date, last: date, today: date,
           rules: dict[str, str], empty_days: bool = True) -> str:
    """Events from `first` to `last` inclusive, grouped under each day."""
    by_day: dict[date, list[dict]] = {}
    for event in events:
        span = all_day_span(event)
        days = [span[0] + timedelta(days=i) for i in range((span[1] - span[0]).days + 1)] if span \
            else [event_day(event, zone)]
        for day in days:  # a multi-day event shows on every day it covers
            if day and first <= day <= last:
                by_day.setdefault(day, []).append(event)
    out = []
    day = first
    while day <= last:
        items = sorted(by_day.get(day, []), key=lambda e: (_when(e, zone)[0] or datetime.min.replace(tzinfo=zone)))
        if items or empty_days:
            out.append(day_name(day, today) + (":" if items else ": nothing"))
            out += ["  " + line(e, zone, rules) for e in items]
        day += timedelta(days=1)
    return "\n".join(out)
