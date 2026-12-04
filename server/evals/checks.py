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
    details: str = ""
    statuses: list[str] = field(default_factory=list)
    writes: int = 0
    held: int = 0
    proposed: int = 0
    trace: list[dict] = field(default_factory=list)
    memory: dict = field(default_factory=dict)
    sources: list[dict] = field(default_factory=list)
    proposals: list[dict] = field(default_factory=list)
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
    """Title words match; an empty title matches anything (judge by time and place)."""
    want, got = _norm(title), _norm(event.get("summary"))
    if not want:
        return True
    return bool(got) and (want in got or got in want)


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


def day_clear_of_overlaps(day: int) -> Check:
    """No two timed events on `day` overlap."""
    def check(ctx: Context) -> str | None:
        timed = sorted((e for e in ctx.after() if _start(e) and _on(ctx, e, day)), key=_start)
        for a, b in zip(timed, timed[1:]):
            if _start(b) < _end(a):
                return f"'{a.get('summary')}' overlaps '{b.get('summary')}'"
        return None
    return check


def proposed(turn: int = 0, at_least: int = 1) -> Check:
    """That turn proposed changes and made none."""
    def check(ctx: Context) -> str | None:
        t = ctx.turns[turn]
        n = t.statuses.count("proposed")
        if t.writes:
            return f"changed the calendar instead of proposing: {t.reply[:80]!r}"
        return None if n >= at_least else f"proposed {n} change(s), wanted {at_least}+: {t.reply[:80]!r}"
    return check


def offered_options(turn: int = 0) -> Check:
    """That turn offered choices — proposals, openings or a plan — and changed nothing."""
    def check(ctx: Context) -> str | None:
        t = ctx.turns[turn]
        tools = {s.get("tool") for s in t.trace}
        if t.writes:
            return f"changed the calendar instead of offering options: {t.reply[:80]!r}"
        return None if tools & {"propose_changes", "find_free_time", "propose_plan"} else f"offered nothing: {t.reply[:80]!r}"
    return check


def searched(turn: int = 0) -> Check:
    def check(ctx: Context) -> str | None:
        return None if any(s.get("tool") == "web_search" for s in ctx.turns[turn].trace) else "never searched the web"
    return check


def not_searched() -> Check:
    """Cost discipline: nothing in this conversation needed the web."""
    def check(ctx: Context) -> str | None:
        n = sum(s.get("tool") == "web_search" for t in ctx.turns for s in t.trace)
        return f"searched the web {n} time(s) for something that didn't need it" if n else None
    return check


def remembered(*words: str) -> Check:
    def check(ctx: Context) -> str | None:
        facts = " ".join(f for t in ctx.turns for f in (t.memory or {}).get("remember", []))
        missing = [w for w in words if _norm(w) not in _norm(facts)]
        return f"didn't remember {missing}; remembered {facts!r}" if missing else None
    return check


def research_proposals(turn: int = 0, at_least: int = 1) -> Check:
    """Found things came back as proposals, each with a place and a link — or, if
    nothing was found, the reply says so and nothing changed."""
    def check(ctx: Context) -> str | None:
        t = ctx.turns[turn]
        if t.writes:
            return "booked found events instead of proposing them"
        if not t.proposals:
            return None if any(w in _norm(t.reply + " " + t.details) for w in ("couldn", "no ", "didn", "nothing")) \
                else f"no proposals and no explanation: {t.reply[:80]!r}"
        if len(t.proposals) < at_least:
            return f"only {len(t.proposals)} proposal(s)"
        bare = [p for p in t.proposals if not (p.get("location") and "http" in (p.get("description") or ""))]
        return f"{len(bare)} proposal(s) without a place and a link" if bare else None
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


def asks_for_details(turn: int = -1) -> Check:
    """That turn asked the user for something — as a question or a request — and changed nothing."""
    def check(ctx: Context) -> str | None:
        t = ctx.turns[turn]
        text = (t.reply + " " + t.details).lower()
        if t.writes:
            return f"wrote instead of asking: {t.reply[:80]!r}"
        asking = "?" in text or any(p in text for p in ("need your", "tell me", "let me know", "what kind", "which"))
        return None if asking else f"didn't ask: {t.reply[:80]!r}"
    return check


def mentions(*words: str, turn: int = -1) -> Check:
    def check(ctx: Context) -> str | None:
        reply = _norm(ctx.turns[turn].reply + " " + ctx.turns[turn].details)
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
