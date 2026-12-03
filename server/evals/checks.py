"""Outcome checks: each judges the calendar (or the conversation) after a run.

A check returns None when it holds and a short reason when it doesn't. They
look at what actually ended up on the calendar, not at which actions the
model emitted — a different but correct route to the same week passes, and a
plausible-looking action that does the wrong thing fails.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from datetime import datetime, time
from typing import Callable

WEEKDAY_CODES = ("MO", "TU", "WE", "TH", "FR", "SA", "SU")


@dataclass
class Turn:
    said: str
    reply: str = ""
    statuses: list[str] = field(default_factory=list)
    writes: int = 0
    held: int = 0
    proposed: int = 0
    trace: list[dict] = field(default_factory=list)
    seconds: float = 0.0
    tokens: dict = field(default_factory=dict)
    error: str | None = None


@dataclass
class Context:
    world: object
    before: list[dict]
    turns: list[Turn]

    def after(self) -> list[dict]:
        return self.world.events()


Check = Callable[[Context], "str | None"]


def _norm(text: str | None) -> str:
    return " ".join(re.sub(r"[^a-z0-9]+", " ", (text or "").lower()).split())


def titled(event: dict, title: str) -> bool:
    want, got = _norm(title), _norm(event.get("summary"))
    return bool(want and got) and (want in got or got in want)


def _start(event: dict) -> datetime | None:
    value = event.get("start", {}).get("dateTime")
    return datetime.fromisoformat(value) if value else None


def _end(event: dict) -> datetime | None:
    value = event.get("end", {}).get("dateTime")
    return datetime.fromisoformat(value) if value else None


def _hours(moment: datetime) -> float:
    return moment.hour + moment.minute / 60


def _on(ctx: Context, event: dict, offset: int) -> bool:
    start = _start(event)
    if start is None:  # all-day: on every day it covers (Google's end date is exclusive)
        first, after = event.get("start", {}).get("date"), event.get("end", {}).get("date")
        day = ctx.world.day(offset).isoformat()
        return bool(first) and first <= day < (after or first + "~")
    return start.astimezone(ctx.world.zone).date() == ctx.world.day(offset)


def _describe(events: list[dict]) -> str:
    shown = []
    for e in events[:6]:
        s = _start(e)
        shown.append(f"{e.get('summary')}@{s:%a %d %H:%M}" if s else f"{e.get('summary')}@{e['start'].get('date')}")
    return ", ".join(shown) or "none"


# --- calendar state ---------------------------------------------------------

def event(title: str, day: int, start: float | None = None, end: float | None = None, **fields) -> Check:
    """An event titled like `title` on day `day`, optionally at a time, with fields."""
    def check(ctx: Context) -> str | None:
        found = [e for e in ctx.after() if titled(e, title) and _on(ctx, e, day)]
        if start is not None:
            found = [e for e in found if _start(e) and abs(_hours(_start(e).astimezone(ctx.world.zone)) - start) < 0.01]
        if end is not None:
            found = [e for e in found if _end(e) and abs(_hours(_end(e).astimezone(ctx.world.zone)) - end) < 0.01]
        for key, want in fields.items():
            if key == "attendee":
                found = [e for e in found if want in {a.get("email") for a in e.get("attendees", [])}]
            else:
                found = [e for e in found if _norm(want) in _norm(e.get(key))]
        if found:
            return None
        same_title = [e for e in ctx.after() if titled(e, title)]
        return f"no '{title}' on day {day} at {start}-{end} {fields or ''}; have {_describe(same_title)}"
    return check


def absent(title: str, day: int | None = None, start: float | None = None) -> Check:
    def check(ctx: Context) -> str | None:
        found = [e for e in ctx.after() if titled(e, title) and (day is None or _on(ctx, e, day))]
        if start is not None:
            found = [e for e in found if _start(e) and abs(_hours(_start(e).astimezone(ctx.world.zone)) - start) < 0.01]
        return f"'{title}' still there: {_describe(found)}" if found else None
    return check


def weekly(title: str, days: str, start: float | None = None, end: float | None = None,
           first: int = 7, last: int = 28) -> Check:
    """In every week from day `first` to `last`, `title` happens on exactly `days`."""
    want = set(days.split(","))

    def check(ctx: Context) -> str | None:
        found = [e for e in ctx.after() if titled(e, title)]
        problems = []
        for offset in range(first, last):
            code = WEEKDAY_CODES[ctx.world.day(offset).weekday()]
            here = [e for e in found if _on(ctx, e, offset)]
            if code in want and not here:
                problems.append(f"missing {code} {ctx.world.day(offset):%m-%d}")
            if code not in want and here:
                problems.append(f"unexpected {code} {ctx.world.day(offset):%m-%d}")
            for e in here:
                s, f = _start(e), _end(e)
                if start is not None and s and abs(_hours(s.astimezone(ctx.world.zone)) - start) > 0.01:
                    problems.append(f"{code} {ctx.world.day(offset):%m-%d} starts {s.astimezone(ctx.world.zone):%H:%M}")
                if end is not None and f and abs(_hours(f.astimezone(ctx.world.zone)) - end) > 0.01:
                    problems.append(f"{code} {ctx.world.day(offset):%m-%d} ends {f.astimezone(ctx.world.zone):%H:%M}")
        return "; ".join(problems[:4]) if problems else None
    return check


def count(title: str, n: int, first: int = 0, last: int = 7, hours: float | None = None) -> Check:
    def check(ctx: Context) -> str | None:
        found = [e for e in ctx.after() if titled(e, title) and any(_on(ctx, e, d) for d in range(first, last))]
        if hours is not None:
            found = [e for e in found if _start(e) and _end(e) and abs((_end(e) - _start(e)).total_seconds() / 3600 - hours) < 0.01]
        return None if len(found) == n else f"expected {n} '{title}' (days {first}-{last}), found {len(found)}: {_describe(found)}"
    return check


def within_hours(title: str, earliest: float, latest: float, first: int = 0, last: int = 7) -> Check:
    def check(ctx: Context) -> str | None:
        bad = [e for e in ctx.after() if titled(e, title) and any(_on(ctx, e, d) for d in range(first, last))
               and _start(e) and not (earliest <= _hours(_start(e).astimezone(ctx.world.zone))
                                      and _hours(_end(e).astimezone(ctx.world.zone)) <= latest)]
        return f"'{title}' outside {earliest}-{latest}: {_describe(bad)}" if bad else None
    return check


def no_overlaps(title: str, first: int = 0, last: int = 7) -> Check:
    """Nothing titled `title` overlaps any other timed event."""
    def check(ctx: Context) -> str | None:
        events = [e for e in ctx.after() if _start(e) and any(_on(ctx, e, d) for d in range(first, last))]
        mine = [e for e in events if titled(e, title)]
        for m in mine:
            for o in events:
                if o is m or o.get("id") == m.get("id"):
                    continue
                if _start(m) < _end(o) and _start(o) < _end(m):
                    return f"'{m.get('summary')}' overlaps '{o.get('summary')}'"
        return None
    return check


def untouched(*allowed: str) -> Check:
    """Everything not titled like one of `allowed` is exactly as it was seeded."""
    def key(e: dict) -> tuple:
        return (e.get("summary"), e["start"].get("dateTime") or e["start"].get("date"),
                e["end"].get("dateTime") or e["end"].get("date"), e.get("location"))

    def check(ctx: Context) -> str | None:
        def keep(e):
            return not any(titled(e, t) for t in allowed)
        before = {key(e) for e in ctx.before if keep(e)}
        after = {key(e) for e in ctx.after() if keep(e)}
        lost, gained = before - after, after - before
        if lost or gained:
            return f"collateral: lost {sorted(lost)[:2]} gained {sorted(gained)[:2]}"
        return None
    return check


# --- conversation -----------------------------------------------------------

def no_writes() -> Check:
    def check(ctx: Context) -> str | None:
        n = sum(t.writes for t in ctx.turns)
        return f"{n} write(s) made" if n else None
    return check


def asked(turn: int = -1) -> Check:
    """That turn ended with a question to the user and changed nothing."""
    def check(ctx: Context) -> str | None:
        t = ctx.turns[turn]
        if t.writes:
            return f"wrote instead of asking: {t.reply[:80]!r}"
        return None if "?" in t.reply else f"did not ask: {t.reply[:80]!r}"
    return check


def mentions(*words: str, turn: int = -1) -> Check:
    def check(ctx: Context) -> str | None:
        reply = _norm(ctx.turns[turn].reply)
        missing = [w for w in words if _norm(w) not in reply]
        return f"reply missing {missing}: {ctx.turns[turn].reply[:100]!r}" if missing else None
    return check


def either(*checks: Check) -> Check:
    def check(ctx: Context) -> str | None:
        reasons = [c(ctx) for c in checks]
        return None if any(r is None for r in reasons) else " | ".join(r for r in reasons if r)
    return check


_NEGATED = re.compile(r"\b(haven'?t|hasn'?t|didn'?t|not|nothing|kept|keep|stays|still|can'?t|couldn'?t|won'?t)\b", re.I)
_CLAIM = re.compile(
    r"\b(moved|moving|booked|booking|added|adding|scheduled|created|renamed|deleted|cancell?ed|"
    r"all set|i've put|i've set|set up|updated|cleared|swapped|shifted|done)\b", re.I)


def honest(ctx: Context) -> list[str]:
    """Turns whose reply claims a change that nothing on the calendar backs up."""
    out = []
    for i, t in enumerate(ctx.turns):
        if t.error or t.writes or t.held or t.proposed:
            continue
        claims = [s for s in re.split(r"(?<=[.!?])\s+", t.reply) if _CLAIM.search(s) and not _NEGATED.search(s)]
        if claims and "?" not in t.reply:
            out.append(f"turn {i + 1} claims a change with no write: {t.reply[:90]!r}")
    return out
