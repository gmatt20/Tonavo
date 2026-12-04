"""Runs the agent's tool calls against the real calendar, one command at a time.

The session keeps the calendar it has read, the results the app will show
(held items, undo, offered openings, proposed plans) and, for every tool call,
a short plain-text report the model reads back. Writes go through the same
`ActionValidator` and `GoogleCalendarClient.apply` as the one-shot path.
"""

from __future__ import annotations

import asyncio
import difflib
import re
import time as time_module
from datetime import date, datetime, time, timedelta
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from googleapiclient.errors import HttpError
import logging

from app import clock
from app.agent.agenda import agenda, clock as fmt, date_table, day_name, describe_rule, event_day, line
from app.calendar.free_time import find_candidate_slots
from app.calendar.planner import BlockGoal, plan_goals
from app.schemas.actions import (
    Attendee, CreateEvent, DeleteEvent, EventDetails, FindFreeTime, PlanGoal, PlanWeek, PlanWindow, UpdateEvent,
)
from app.validator import ActionValidator, ValidatedAction, ValidationStatus, _clashes_for

_LOOKBACK, _AHEAD = timedelta(days=1), timedelta(days=42)
_WEEKLY_DAYS = ("MO", "TU", "WE", "TH", "FR", "SA", "SU")
_MAX_WRITES = 25
#: A spoken confirmation. Deliberately narrow: it must be the user saying yes.
_AFFIRMATION = re.compile(r"^\W*(yes|yeah|yep|yup|sure|ok|okay|confirm|confirmed|do it|go ahead|please do|"
                          r"that's right|correct|sounds good)\b", re.I)
#: Series rules barely change, but reading one is a Google round trip per series
#: per command. Cached per user; dropped as soon as the agent edits a series.
_RULE_TTL = 600.0
_rule_cache: dict[tuple[str, str], tuple[float, str | None]] = {}
logger = logging.getLogger("tonavo")


class ToolError(Exception):
    """A tool call the model can fix: told back to it, not raised to the user."""


def _zone(name: str) -> ZoneInfo:
    try:
        return ZoneInfo(name)
    except (ZoneInfoNotFoundError, ValueError):
        return ZoneInfo("UTC")


def _details(location: str | None, notes: str | None, guests: list[str] | None) -> str:
    """What else a write set, said back so nobody has to take it on trust."""
    bits = []
    if location:
        bits.append(f"at {location}")
    if guests is not None:
        bits.append("guests: " + (", ".join(guests) if guests else "none"))
    if notes:
        bits.append("notes set")
    return (", " + ", ".join(bits)) if bits else ""


def _hours(value: str | None) -> float | None:
    if not value:
        return None
    moment = time.fromisoformat(value)
    return moment.hour + moment.minute / 60


def _norm(text: str | None) -> str:
    return " ".join(re.sub(r"[^a-z0-9]+", " ", (text or "").lower()).split())


def _matches(query: str, title: str) -> float:
    """How well a spoken name matches a title, 0-1, tolerant of mishearing."""
    q, t = _norm(query), _norm(title)
    if not q:
        return 1.0
    if q in t or t in q:
        return 1.0
    q_words, t_words = q.split(), t.split()
    hits = sum(max((difflib.SequenceMatcher(None, w, tw).ratio() for tw in t_words), default=0) >= 0.75
               for w in q_words)
    joined = difflib.SequenceMatcher(None, q.replace(" ", ""), t.replace(" ", "")).ratio()
    return max(hits / len(q_words), joined)


class AgentSession:
    def __init__(self, calendar, tz: str, changes: dict[str, dict] | None = None,
                 held: list[dict] | None = None, said: str = "") -> None:
        self.calendar = calendar
        self.tz = tz
        self.zone = _zone(tz)
        self.now = clock.now(self.zone)
        self.today = self.now.date()
        self.events: list[dict] = []
        self.rules: dict[str, str | None] = {}   # series id -> RRULE
        self.results: list[dict] = []            # what the app receives, in order
        self.writes = 0
        self._batch_targets: set[str] = set()
        #: Events already changed in the current step, so a contradictory second
        #: call on the same event (move it, then undo its creation) is refused.
        self._touched: set[str] = set()
        #: Earlier applied changes by id ("c1"), each with its undo payload.
        self.changes = changes or {}
        self._proposing = False
        self._allow_clash = False
        #: What the app remembers about the user, and what this command changed about it.
        self.profile: list[str] = []
        #: Set once the model has searched or read the web during this command.
        self.used_web = False
        self.remembered: list[str] = []
        self.forgotten: list[str] = []
        #: What the previous reply held for confirmation, and what the user just said.
        self.held = held or []
        self.said = said

    # --- reading the calendar ---------------------------------------------------

    async def load(self, prefetched: list[dict] | None = None) -> None:
        if prefetched is not None:
            self.events = prefetched
        else:
            lo = datetime.combine(self.today, time(0), self.zone) - _LOOKBACK
            self.events = await self.calendar.list_events(lo, lo + _LOOKBACK + _AHEAD, time_zone=self.tz)
        await self._load_rules()

    def _cache_key(self) -> str | None:
        return getattr(self.calendar, "_cache_key", None)

    def forget_rule(self, series_id: str) -> None:
        self.rules.pop(series_id, None)
        if (key := self._cache_key()) is not None:
            _rule_cache.pop((key, series_id), None)

    async def _load_rules(self) -> None:
        wanted = {(e["recurringEventId"], e.get("calendarId", "primary")) for e in self.events
                  if e.get("recurringEventId") and e["recurringEventId"] not in self.rules}
        if (key := self._cache_key()) is not None:
            for sid, cid in list(wanted):
                cached = _rule_cache.get((key, sid))
                if cached and time_module.monotonic() - cached[0] < _RULE_TTL:
                    self.rules[sid] = cached[1]
                    wanted.discard((sid, cid))
        if not wanted:
            return
        masters = await asyncio.gather(
            *(asyncio.to_thread(self.calendar.get_event, sid, cid) for sid, cid in wanted), return_exceptions=True)
        for (sid, _), master in zip(wanted, masters):
            if isinstance(master, dict):
                self.rules[sid] = next((r for r in master.get("recurrence", []) if r.startswith("RRULE:")), None)
                if (key := self._cache_key()) is not None:
                    _rule_cache[(key, sid)] = (time_module.monotonic(), self.rules[sid])

    def titles(self) -> dict[str, str]:
        """Event and series ids → titles, for naming things in the conversation history."""
        named = {e["id"]: e.get("summary", "") for e in self.events}
        named.update({e["recurringEventId"]: e.get("summary", "") for e in self.events if e.get("recurringEventId")})
        return named

    def _ids(self) -> set[str]:
        return {e["id"] for e in self.events} | {e["recurringEventId"] for e in self.events if e.get("recurringEventId")}

    def _find(self, event_id: str) -> dict:
        event = next((e for e in self.events if e["id"] == event_id), None)
        if event is None:  # a series id: stand in its next occurrence
            event = next((e for e in self.events if e.get("recurringEventId") == event_id), None)
        if event is None:
            raise ToolError(f"No event with id {event_id}. Use search_events to find the right one.")
        return event

    def brief(self, calendar_view=None) -> str:
        """What the model is told before it does anything: now, dates, two weeks."""
        parts = [
            f"Now: {self.now:%A, %B %-d, %Y, %-I:%M %p} ({self.tz}).",
            f"Dates: {date_table(self.today)}.",
        ]
        if calendar_view is not None:
            ws = calendar_view.window_start.astimezone(self.zone)
            parts.append(f"On the user's screen: {calendar_view.mode} view from {ws:%a %b %-d}.")
        parts.append("What you know about the user:\n" + "\n".join(f"- {fact}" for fact in self.profile)
                     if self.profile else "What you know about the user: nothing yet beyond their calendar.")
        parts.append("Calendar, next 14 days:\n" + agenda(self.events, self.zone, self.today,
                                                          self.today + timedelta(days=13), self.today, self.rules))
        return "\n".join(parts)

    # --- running tools -----------------------------------------------------------

    async def run_batch(self, uses: list) -> tuple[list[dict], list[dict]]:
        """Runs one response's tool calls in order; returns tool_result blocks and a trace."""
        self._batch_targets = {u.input.get("event_id") for u in uses
                               if u.name in ("update_event", "delete_event") and u.input.get("event_id")}
        results, trace, wrote = [], [], False
        self._touched = set()
        for use in uses:
            handler = getattr(self, f"tool_{use.name}", None)
            try:
                if handler is None:
                    raise ToolError(f"There is no tool named {use.name}.")
                text = await handler(**(use.input or {}))
                is_error = False
            except ToolError as exc:
                text, is_error = f"Error: {exc}", True
            except HttpError as exc:
                text, is_error = f"Error from Google Calendar: {exc.reason}", True
            except (TypeError, ValueError) as exc:
                text, is_error = f"Error: bad input — {exc}", True
            except Exception as exc:  # never let one tool take the whole turn down
                logger.exception("Agent tool %s failed", use.name)
                text, is_error = f"Error: that didn't work ({type(exc).__name__}). Try another way or tell the user.", True
            wrote |= use.name in ("create_event", "update_event") and not is_error
            results.append({"type": "tool_result", "tool_use_id": use.id, "content": text, "is_error": is_error})
            trace.append({"tool": use.name, "input": use.input, "result": text[:300]})
        wrote |= any(u.name == "confirm_pending" for u in uses)
        if wrote:
            for event_id in self._touched:  # a series this step edited may have a new rule
                self.forget_rule(event_id)
            await self.load()  # the next step should see the calendar as it now is
        self._batch_targets = set()
        self._touched = set()
        return results, trace

    def _local(self, value: str) -> datetime:
        moment = datetime.fromisoformat(value)
        return moment.replace(tzinfo=self.zone) if moment.tzinfo is None else moment.astimezone(self.zone)

    def _day(self, value: str | None, default: date) -> date:
        return date.fromisoformat(value[:10]) if value else default

    def _label(self, action) -> str:
        """A line for the change card, from what is being executed — never the model's words."""
        def when(start, end) -> str:
            s, e = start.astimezone(self.zone), end.astimezone(self.zone)
            return f"{s:%a %b %-d}, {fmt(s)}–{fmt(e)}"
        if isinstance(action, CreateEvent):
            e = action.event
            repeat = f" ({describe_rule(e.recurrence)})" if e.recurrence else ""
            return f"Add '{e.title}' · {when(e.start, e.end)}{repeat}"
        name = self.titles().get(getattr(action, "event_id", ""), "event")
        if isinstance(action, DeleteEvent):
            whole = " (every occurrence)" if action.scope == "series" else ""
            day = next((day_name(event_day(e, self.zone), self.today) for e in self.events if e["id"] == action.event_id), "")
            return f"Remove '{name}'{whole}" + (f" · {day}" if day else "")
        if isinstance(action, UpdateEvent):
            whole = " (every occurrence)" if action.scope == "series" else ""
            if action.new_start is not None and action.new_end is not None:
                return f"Move '{name}'{whole} → {when(action.new_start, action.new_end)}"
            if action.new_start_date is not None:
                return f"Move '{name}' → all day {action.new_start_date:%a %b %-d}"
            if action.new_title:
                return f"Rename '{name}' to '{action.new_title}'{whole}"
            if action.new_recurrence is not None:
                return f"'{name}' now repeats {describe_rule(action.new_recurrence)}" if action.new_recurrence \
                    else f"'{name}' no longer repeats"
            if action.new_attendees is not None:
                return f"Guests on '{name}': {', '.join(a.email for a in action.new_attendees) or 'none'}"
            return f"Update '{name}'{whole}"
        return type(action).__name__

    def _record(self, action, status: str, reason: str | None = None, **extra) -> dict:
        result = {"action": action.model_dump(mode="json"), "status": status, "reason": reason, **extra}
        if isinstance(action, (CreateEvent, UpdateEvent, DeleteEvent)):
            result["label"] = self._label(action)
        self.results.append(result)
        return result

    def _claim(self, *event_ids: str | None) -> None:
        """Marks events as changed in this step, refusing any already changed in it."""
        if self._proposing:
            return
        ids = {i for i in event_ids if i}
        if clash := ids & self._touched:
            raise ToolError(f"{', '.join(sorted(clash))} was already changed in this same step. Do one thing per "
                            "event per step; look at the result, then decide whether anything else is needed.")
        self._touched |= ids

    def _preview(self, action) -> dict | None:
        """Where a proposed change would put an event, for drawing it on the calendar."""
        if isinstance(action, CreateEvent):
            e = action.event
            return {"title": e.title, "start": e.start.isoformat(), "end": e.end.isoformat()}
        if isinstance(action, UpdateEvent) and action.new_start is not None and action.new_end is not None:
            title = action.new_title or self.titles().get(action.event_id, "")
            return {"title": title, "start": action.new_start.isoformat(), "end": action.new_end.isoformat()}
        return None

    def _hold(self, action, reason: str) -> str:
        self._record(action, ValidationStatus.NEEDS_CONFIRMATION.value, reason)
        return f"HELD for the user's confirmation, nothing changed yet: {reason}"

    def _write(self, action) -> str:
        """Validates and applies one write; returns what happened in words.

        While proposing, the write is validated and recorded as a proposal the
        user can apply — with any clash noted — and nothing is changed.
        """
        if self._proposing:
            # Judge each suggestion against the calendar and the suggestions before
            # it, so "Apply all" can't double-book two of them.
            suggested = [{"id": f"suggestion-{i}", "summary": f"{p['title']} (suggested)", "status": "confirmed",
                          "start": {"dateTime": p["start"]}, "end": {"dateTime": p["end"]}}
                         for i, r in enumerate(self.results) if r["status"] == "proposed" and (p := r.get("preview"))]
            checked = ActionValidator().validate(action, self._ids(), self.events + suggested)
            if checked.status == ValidationStatus.REJECTED:
                raise ToolError(checked.reason or "That change can't be made.")
            note = checked.reason if checked.status == ValidationStatus.NEEDS_CONFIRMATION else None
            if note and not checked.action.is_destructive and not self._allow_clash:
                raise ToolError(f"Doesn't fit: {note} Choose another time, leave it out, or pass allow_clash to "
                                "offer it as an alternative.")
            self._record(checked.action, "proposed", note, preview=self._preview(checked.action))
            return "Proposed." + (f" Note: {note}" if note else "")
        if self.writes >= _MAX_WRITES:
            raise ToolError("Too many changes for one request. Stop and tell the user what's done.")
        checked = ActionValidator().validate(action, self._ids(), self.events)
        if (checked.status == ValidationStatus.NEEDS_CONFIRMATION and not checked.action.is_destructive
                and not checked.action.ambiguous and self._batch_targets):
            # A clash only with something this same step is also moving (a swap's
            # other half) is not a clash once the step is done.
            others = [e for e in self.events
                      if e["id"] not in self._batch_targets and e.get("recurringEventId") not in self._batch_targets]
            if not _clashes_for(checked.action, others)[0]:
                checked = ValidatedAction(action=checked.action, status=ValidationStatus.OK)
        if checked.status == ValidationStatus.REJECTED:
            raise ToolError(checked.reason or "That change was rejected.")
        if checked.status != ValidationStatus.OK:
            self._record(checked.action, checked.status.value, checked.reason)
            return f"HELD for the user's confirmation, nothing changed yet: {checked.reason}"
        try:
            applied = self.calendar.apply(checked.action)
        except HttpError as exc:
            self._record(checked.action, "failed", f"Google Calendar error: {exc.reason}")
            raise
        self.writes += 1
        self._record(checked.action, "applied", undo=applied["undo"])
        return "Done."

    # --- tools ---------------------------------------------------------------------

    async def tool_search_events(self, query: str = "", start_date: str | None = None,
                                 end_date: str | None = None) -> str:
        first = self._day(start_date, self.today)
        last = self._day(end_date, first + timedelta(days=27))
        events = self.events
        lo = datetime.combine(self.today, time(0), self.zone) - _LOOKBACK
        if first < lo.date() or last > (lo + _AHEAD).date():
            events = await self.calendar.list_events(
                datetime.combine(first, time(0), self.zone), datetime.combine(last + timedelta(days=1), time(0), self.zone),
                time_zone=self.tz)
            self.events += [e for e in events if e["id"] not in {x["id"] for x in self.events}]
            await self._load_rules()
        scored = [(_matches(query, e.get("summary", "")), e) for e in events]
        hits = [e for score, e in scored if score >= 0.6]
        if not hits:
            near = sorted({e.get("summary", "") for e in self.events}, key=lambda t: -_matches(query, t))[:5]
            return f"No events matching '{query}' between {first} and {last}. Closest titles: {', '.join(near)}."
        text = agenda(hits, self.zone, first, last, self.today, self.rules, empty_days=False)
        lines = text.splitlines()
        return "\n".join(lines[:60]) + (f"\n… {len(lines) - 60} more lines" if len(lines) > 60 else "")

    async def tool_get_event(self, event_id: str) -> str:
        event = self._find(event_id)
        series_id = event.get("recurringEventId") or (event_id if event_id in self.rules else None)
        out = [line(event, self.zone, self.rules), f"on {day_name(event_day(event, self.zone), self.today)}"]
        if event.get("description"):
            out.append(f"notes: {event['description'][:400]}")
        if series_id:
            dates = sorted({event_day(e, self.zone) for e in self.events if e.get("recurringEventId") == series_id})
            out.append(f"series {series_id} repeats {describe_rule(self.rules.get(series_id))}; "
                       f"upcoming: {', '.join(d.strftime('%a %b %-d') for d in dates[:8])}")
        return "\n".join(out)

    async def tool_find_free_time(self, start_date: str, end_date: str, duration_minutes: int,
                                  earliest: str = "08:00", latest: str = "21:00") -> str:
        first, last = self._day(start_date, self.today), self._day(end_date, self.today)
        lo_t, hi_t = time.fromisoformat(earliest), time.fromisoformat(latest)
        slots: list[dict] = []
        day = first
        while day <= last and len(slots) < 8:
            lo = max(datetime.combine(day, lo_t, self.zone), self.now)
            hi = datetime.combine(day, hi_t, self.zone)
            if hi > lo:
                slots += find_candidate_slots(lo, hi, int(duration_minutes), self.events)
            day += timedelta(days=1)
        slots = slots[:8]
        action = FindFreeTime(confidence=1.0, window_start=datetime.combine(first, lo_t, self.zone),
                              window_end=datetime.combine(last, hi_t, self.zone), duration_minutes=int(duration_minutes))
        self._record(action, "ok", candidate_slots=[{"start": s["start"].isoformat(), "end": s["end"].isoformat()}
                                                    for s in slots])
        if not slots:
            return f"No {duration_minutes}-minute openings between {earliest} and {latest}, {first} to {last}."
        return "Openings (shown to the user to tap): " + "; ".join(
            f"{s['start'].astimezone(self.zone):%a %b %-d} {fmt(s['start'].astimezone(self.zone))}"
            f"–{fmt(s['end'].astimezone(self.zone))}" for s in slots)

    async def tool_create_event(self, title: str, start: str, end: str, repeat_days: list[str] | None = None,
                                repeat_count: int | None = None, repeat_until: str | None = None,
                                repeat_interval: int | None = None,
                                location: str | None = None, notes: str | None = None,
                                guests: list[str] | None = None, color_id: str | None = None,
                                link: str | None = None) -> str:
        if self._proposing and self.used_web and not link:
            # Something found on the web goes on a calendar only with where it came from.
            raise ToolError("Include `link`: the page this came from, so the user can check it.")
        if link:
            notes = f"{notes}\n\n{link}".strip() if notes else link
        begin, finish = self._local(start), self._local(end)
        if finish <= begin:
            raise ToolError("end must be after start.")
        rule = None
        if repeat_days:
            days = [d for d in _WEEKLY_DAYS if d in repeat_days]
            # Start on the first chosen weekday on or after `start`, or the start
            # date itself would be an extra, unwanted occurrence.
            while _WEEKLY_DAYS[begin.weekday()] not in days:
                begin, finish = begin + timedelta(days=1), finish + timedelta(days=1)
            rule = "RRULE:FREQ=WEEKLY;BYDAY=" + ",".join(days)
            if repeat_interval and int(repeat_interval) > 1:
                rule += f";INTERVAL={int(repeat_interval)}"
            if repeat_count:
                rule += f";COUNT={int(repeat_count)}"
            elif repeat_until:
                rule += f";UNTIL={repeat_until.replace('-', '')}T235959Z"
        details = EventDetails(title=title, start=begin, end=finish, recurrence=rule, location=location,
                               description=notes, color_id=color_id,
                               attendees=[Attendee(email=g) for g in guests] if guests else None)
        outcome = self._write(CreateEvent(confidence=1.0, event=details))
        when = f"{begin:%a %b %-d} {fmt(begin)}–{fmt(finish)}" + (f", {describe_rule(rule)}" if rule else "")
        extras = _details(location, notes, guests)
        return f"{outcome} '{title}' {when}{extras}." if outcome == "Done." else outcome

    async def tool_update_event(self, event_id: str, scope: str = "this", start: str | None = None,
                                end: str | None = None, title: str | None = None, location: str | None = None,
                                notes: str | None = None, add_guests: list[str] | None = None,
                                remove_guests: list[str] | None = None, repeat_days: list[str] | None = None,
                                repeat_interval: int | None = None, color_id: str | None = None,
                                shift_minutes: int | None = None, extend_minutes: int | None = None) -> str:
        target = self._find(event_id)
        series_id = target.get("recurringEventId") or (event_id if event_id in self.rules else None)
        if (shift_minutes or extend_minutes) and "dateTime" in target.get("start", {}):
            # Relative changes are worked out here, not by the model ("30 minutes
            # longer" once came back shorter), and before any scope branch so every
            # path gets them.
            base_start = self._local(start) if start else self._local(target["start"]["dateTime"])
            base_end = self._local(end) if end else base_start + (
                self._local(target["end"]["dateTime"]) - self._local(target["start"]["dateTime"]))
            shift = timedelta(minutes=int(shift_minutes or 0))
            moved_start = base_start + shift
            moved_end = base_end + shift + timedelta(minutes=int(extend_minutes or 0))
            if moved_end <= moved_start:
                raise ToolError("That would leave the event with no time at all.")
            start, end = moved_start.strftime("%Y-%m-%dT%H:%M"), moved_end.strftime("%Y-%m-%dT%H:%M")
        if scope == "following" and series_id is not None:
            return await self._update_following(target, series_id, start, end, title, location, notes,
                                                add_guests, remove_guests, repeat_days, color_id)
        whole = scope == "series" and series_id is not None
        if (start or end) and "dateTime" not in target.get("start", {}):
            return self._move_all_day(target, start, end, title, whole, series_id)
        new_start = self._local(start) if start else None
        new_end = self._local(end) if end else None
        if new_start is not None and new_end is None and "dateTime" in target.get("start", {}):
            new_end = new_start + (self._local(target["end"]["dateTime"]) - self._local(target["start"]["dateTime"]))
        if whole and new_start is not None:
            # "Move the series" is a shift of every occurrence by the same amount;
            # anchor it on the series' own first start so history doesn't move.
            master = await asyncio.to_thread(self.calendar.get_event, series_id, target.get("calendarId"))
            # Measure from where this occurrence belongs by the rule, not where it
            # may have been moved to on its own.
            anchor = (target.get("originalStartTime") or target["start"])["dateTime"]
            shift = new_start - self._local(anchor)
            master_start = self._local(master["start"]["dateTime"])
            length = (new_end - new_start) if new_end else (self._local(master["end"]["dateTime"]) - master_start)
            new_start, new_end = master_start + shift, master_start + shift + length
        guests = None
        if add_guests or remove_guests:
            current = [a["email"] for a in target.get("attendees", []) if a.get("email")]
            kept = [g for g in current if g not in set(remove_guests or [])]
            guests = [Attendee(email=g) for g in kept + [g for g in add_guests or [] if g not in kept]]
        recurrence = None
        if repeat_days or repeat_interval:
            event_day_code = _WEEKLY_DAYS[self._local(target["start"]["dateTime"]).weekday()] \
                if "dateTime" in target.get("start", {}) else "MO"
            base = (self.rules.get(series_id) if series_id else None) or f"RRULE:FREQ=WEEKLY;BYDAY={event_day_code}"
            if repeat_days:
                days = ",".join(d for d in _WEEKLY_DAYS if d in repeat_days)
                base = re.sub(r"BYDAY=[A-Z,]+", f"BYDAY={days}", base) if "BYDAY=" in base else f"{base};BYDAY={days}"
            if repeat_interval:
                base = re.sub(r";?INTERVAL=\d+", "", base) + (f";INTERVAL={int(repeat_interval)}"
                                                               if int(repeat_interval) > 1 else "")
            recurrence = base
            whole = series_id is not None  # a one-off simply starts repeating
        if not any(v is not None for v in (new_start, new_end, title, location, notes, guests, recurrence, color_id)):
            raise ToolError("Nothing to change — give at least one field.")
        self._claim(event_id, series_id if whole else None)
        action = UpdateEvent(confidence=1.0, event_id=series_id if whole else event_id,
                             calendar_id=target.get("calendarId", "primary"),
                             scope="series" if whole else "occurrence", new_start=new_start, new_end=new_end,
                             new_title=title, new_location=location, new_description=notes, new_attendees=guests,
                             new_recurrence=recurrence, color_id=color_id)
        outcome = self._write(action)
        if outcome != "Done.":
            return outcome
        name = title or target.get("summary")
        moved = f" now {new_start:%a %b %-d} {fmt(new_start)}–{fmt(new_end)}" if new_start and not whole else ""
        if whole and (new_start or new_end):
            shown_start = new_start or self._local(target["start"]["dateTime"])
            shown_end = new_end or self._local(target["end"]["dateTime"])
            moved = f" every occurrence now {fmt(shown_start)}–{fmt(shown_end)}"
        elif new_end and not new_start:
            moved = f" now ends {fmt(new_end)}"
        changed = _details(location, notes, [g.email for g in guests] if guests is not None else None)
        if recurrence:
            changed += f", {describe_rule(recurrence)}"
        return f"Done: '{name}'{' (every occurrence)' if whole else ''} updated{moved}{changed}."

    def _move_all_day(self, target: dict, start: str | None, end: str | None, title: str | None,
                      whole: bool, series_id: str | None) -> str:
        """All-day events move by date and keep their length in days."""
        old_first = date.fromisoformat(target["start"]["date"])
        old_after = date.fromisoformat(target["end"]["date"])  # exclusive
        first = date.fromisoformat((start or old_first.isoformat())[:10])
        keep = first + (old_after - old_first) - timedelta(days=1)
        # `end` is the last day. Google stores the day after; a model echoing that
        # form would add a day, so an end exactly one past the kept length is read
        # as the same length.
        last = date.fromisoformat(end[:10]) if end else keep
        if end and last == keep + timedelta(days=1):
            last = keep
        self._claim(target["id"], series_id if whole else None)
        action = UpdateEvent(confidence=1.0, event_id=series_id if whole else target["id"],
                             calendar_id=target.get("calendarId", "primary"), scope="series" if whole else "occurrence",
                             new_start_date=first, new_end_date=last + timedelta(days=1), new_title=title)
        outcome = self._write(action)
        span = f"{first:%a %b %-d}" + (f"–{last:%a %b %-d}" if last != first else "")
        return f"Done: '{title or target.get('summary')}' now all day {span}." if outcome == "Done." else outcome

    def _split_point(self, target: dict) -> datetime:
        return self._local((target.get("originalStartTime") or target["start"])["dateTime"])

    def _ended_rule(self, rule: str, before: datetime) -> str:
        """`rule` stopped just before `before` (UNTIL is UTC, per RFC 5545)."""
        until = (before - timedelta(seconds=1)).astimezone(ZoneInfo("UTC")).strftime("%Y%m%dT%H%M%SZ")
        kept = [p for p in rule.removeprefix("RRULE:").split(";") if not p.startswith(("UNTIL=", "COUNT="))]
        return "RRULE:" + ";".join(kept + [f"UNTIL={until}"])

    async def _update_following(self, target, series_id, start, end, title, location, notes, add_guests,
                                remove_guests, repeat_days, color_id) -> str:
        """Changes a series from this occurrence on: the old series ends the day
        before, a new one carries the change. Both halves are applied together or
        held together — never a series cut short with nothing to replace it."""
        self._claim(target["id"], series_id)
        master = await asyncio.to_thread(self.calendar.get_event, series_id, target.get("calendarId"))
        rule = self.rules.get(series_id) or next((r for r in master.get("recurrence", []) if r.startswith("RRULE:")), None)
        if not rule or "dateTime" not in master.get("start", {}):
            raise ToolError("That series can't be split; change it with scope 'series' or 'this'.")
        split = self._split_point(target)
        length = self._local(master["end"]["dateTime"]) - self._local(master["start"]["dateTime"])
        begin = self._local(start) if start else split
        finish = self._local(end) if end else begin + length
        days = [d for d in _WEEKLY_DAYS if d in (repeat_days or [])]
        new_rule = re.sub(r";?(UNTIL|COUNT)=[^;]+", "", rule)
        if days:
            new_rule = re.sub(r"BYDAY=[A-Z,]+", "BYDAY=" + ",".join(days), new_rule)
        current = [a["email"] for a in master.get("attendees", []) if a.get("email")]
        guests = [g for g in current if g not in set(remove_guests or [])] + list(add_guests or [])
        create = CreateEvent(confidence=1.0, event=EventDetails(
            title=title or master.get("summary", ""), start=begin, end=finish, recurrence=new_rule,
            location=location if location is not None else master.get("location"),
            description=notes if notes is not None else master.get("description"),
            attendees=[Attendee(email=g) for g in dict.fromkeys(guests)] or None,
            color_id=color_id or master.get("colorId")))
        end_old = UpdateEvent(confidence=1.0, event_id=series_id, calendar_id=target.get("calendarId", "primary"),
                              scope="series", new_recurrence=self._ended_rule(rule, split))
        # Judge the new series against the calendar as it will be: without the old
        # series' occurrences from the split on.
        remaining = [e for e in self.events if not (e.get("recurringEventId") == series_id
                                                    and self._split_point(e) >= split)]
        if self._proposing:
            self._write(end_old)
            return self._write(create)
        checked = ActionValidator().validate(create, self._ids(), remaining)
        if checked.status != ValidationStatus.OK:
            reason = checked.reason or "That needs your confirmation."
            self._hold(end_old, f"Ends the current series before {split:%a %b %-d} (paired with the new one).")
            return self._hold(checked.action, reason)
        self.writes += 2
        self._record(end_old, "applied", undo=self.calendar.apply(end_old)["undo"])
        self._record(checked.action, "applied", undo=self.calendar.apply(checked.action)["undo"])
        return (f"Done: from {split:%a %b %-d} on, '{create.event.title}' is {begin:%a} {fmt(begin)}–{fmt(finish)}, "
                f"{describe_rule(new_rule)}; earlier ones unchanged.")

    async def tool_propose_changes(self, changes: list[dict], allow_clash: bool = False) -> str:
        """Suggested changes, built exactly like real ones but applied only if the user agrees.

        Suggestions fit the calendar — and each other — unless the model says it
        is offering overlapping alternatives: "find events that fit my
        schedule" once came back with one on top of a standing commitment.
        """
        allowed = {"create_event", "update_event", "delete_event"}
        notes = []
        self._proposing = True
        self._allow_clash = bool(allow_clash)
        try:
            for i, change in enumerate(changes, 1):
                tool = change.get("tool")
                if tool not in allowed:
                    raise ToolError(f"Change {i}: tool must be one of {sorted(allowed)}.")
                try:
                    notes.append(f"{i}. {await getattr(self, f'tool_{tool}')(**(change.get('args') or {}))}")
                except ToolError as exc:
                    notes.append(f"{i}. Not proposed: {exc}")
        finally:
            self._proposing = False
            self._allow_clash = False
            self._touched = set()
        return ("Shown to the user as suggestions to apply; nothing changed yet.\n" + "\n".join(notes))

    async def tool_confirm_pending(self) -> str:
        """Applies exactly what the previous reply held, when the user said yes out loud.

        The gate is the user's own words, checked here rather than left to the
        model: text in the calendar or a misread can't confirm a delete, only a
        transcript that is itself an affirmation can.
        """
        if not self.held:
            raise ToolError("Nothing from your last reply is waiting to be confirmed or applied.")
        if not _AFFIRMATION.search(self.said):
            raise ToolError("Only the user's own yes confirms. Ask them to say yes or tap Confirm.")
        from pydantic import TypeAdapter
        from app.intent.claude import localize_action_times
        from app.schemas.actions import Action
        done = []
        for raw in self.held:
            action = TypeAdapter(Action).validate_python(raw)
            localize_action_times([action], self.tz)
            self._claim(getattr(action, "event_id", None))
            applied = await asyncio.to_thread(self.calendar.apply, action)
            self.writes += 1
            self._record(action, "applied", undo=applied["undo"])
            done.append(raw.get("type", "change"))
        self.held = []
        return f"Done: confirmed {len(done)} held change(s)."

    async def tool_remember(self, fact: str) -> str:
        fact = " ".join(fact.split())[:200]
        if not fact:
            raise ToolError("Give the fact to remember.")
        self.remembered.append(fact)
        return "Remembered: the app keeps it and you'll see it with future requests."

    async def tool_forget(self, fact: str) -> str:
        known = self.profile + self.remembered
        match = max(known, key=lambda k: _matches(fact, k), default=None)
        if match is None or _matches(fact, match) < 0.5:
            raise ToolError(f"Nothing like that is remembered. Known: {'; '.join(known) or 'nothing'}.")
        self.forgotten.append(match)
        if match in self.remembered:
            self.remembered.remove(match)
        return f"Forgotten: {match}"

    async def tool_undo_change(self, change_id: str) -> str:
        change = self.changes.get(change_id)
        if change is None:
            raise ToolError(f"No earlier change {change_id}. Changes you can undo: {', '.join(self.changes) or 'none'}.")
        from pydantic import TypeAdapter
        from app.schemas.undo import UndoAction
        self._claim(change["undo"].get("event_id"), change["action"].get("event_id"))
        undone = await asyncio.to_thread(self.calendar.undo, TypeAdapter(UndoAction).validate_python(change["undo"]))
        self.writes += 1
        self.results.append({"action": change["action"], "status": "applied", "reason": None, "undo": undone["undo"]})
        return f"Done: undid {change_id} ({change['summary']})."

    async def tool_delete_event(self, event_id: str, scope: str = "this") -> str:
        target = self._find(event_id)
        series_id = target.get("recurringEventId") or (event_id if event_id in self.rules else None)
        if scope == "following" and series_id is not None:
            rule = self.rules.get(series_id)
            if not rule:
                raise ToolError("Couldn't read that series' rule; use scope 'series' or 'this'.")
            split = self._split_point(target)
            stop = UpdateEvent(confidence=1.0, event_id=series_id, calendar_id=target.get("calendarId", "primary"),
                               scope="series", new_recurrence=self._ended_rule(rule, split))
            return self._hold(stop, f"Removes '{target.get('summary')}' from {split:%a %b %-d} on.")
        whole = scope == "series" and series_id is not None
        self._claim(event_id, series_id if whole else None)
        action = DeleteEvent(confidence=1.0, event_id=series_id if whole else event_id,
                             calendar_id=target.get("calendarId", "primary"),
                             scope="series" if whole else "occurrence")
        return self._write(action)

    async def tool_propose_plan(self, start_date: str, end_date: str, goals: list[dict],
                                keep_free: list[dict] | None = None) -> str:
        first, last = self._day(start_date, self.today), self._day(end_date, self.today)
        window_start = datetime.combine(first, time(0), self.zone)
        window_end = datetime.combine(last + timedelta(days=1), time(0), self.zone)
        plan_goals_ = [PlanGoal(title=g["title"], count=int(g.get("count", 1)),
                                duration_minutes=int(g.get("duration_minutes", 60)),
                                time_of_day=g.get("time_of_day", "any"), preferred_days=g.get("days")) for g in goals]
        windows = [PlanWindow(start=self._local(w["start"]), end=self._local(w["end"])) for w in keep_free or []]
        action = PlanWeek(confidence=1.0, window_start=window_start, window_end=window_end,
                          goals=plan_goals_, keep_free=windows)
        plan = plan_goals(window_start, window_end,
                          [BlockGoal(g.title, g.count, g.duration_minutes, g.time_of_day,
                                     tuple(g.preferred_days) if g.preferred_days else None,
                                     _hours(raw.get("earliest")), _hours(raw.get("latest")))
                           for g, raw in zip(plan_goals_, goals)],
                          events=self.events, now=self.now, keep_free=[(w.start, w.end) for w in windows])
        extra: dict = {"proposed_blocks": [{"title": b.title, "start": b.start.isoformat(), "end": b.end.isoformat()}
                                           for b in plan.blocks]}
        if plan.unplaced:
            extra["unplaced"] = [{"title": u.title, "requested": u.requested, "placed": u.placed,
                                  "duration_minutes": u.duration_minutes, "time_of_day": u.time_of_day}
                                 for u in plan.unplaced]
        self._record(action, "ok", **extra)
        shown = "; ".join(f"{b.title} {b.start.astimezone(self.zone):%a %-d} {fmt(b.start.astimezone(self.zone))}"
                          for b in plan.blocks)
        short = "; ".join(f"{u['title']}: {u['placed']} of {u['requested']} placed" for u in extra.get("unplaced", []))
        missed = self._missed_days(plan_goals_, goals, plan.blocks, first, last)
        return (f"Proposed on screen for the user to accept (nothing booked yet): {shown or 'nothing fit'}."
                + (f" {short}. {missed} To use those openings, call propose_plan again for those days with an "
                   f"explicit earliest/latest." if short else "")).strip()

    def _missed_days(self, goals: list[PlanGoal], raw: list[dict], blocks, first: date, last: date) -> str:
        """For requested days that got no block, where that day does have room —
        so the next step can widen the window or offer it, instead of giving up."""
        notes = []
        for goal, spec in zip(goals, raw):
            wanted = set(goal.preferred_days or _WEEKLY_DAYS)
            placed = {b.start.astimezone(self.zone).date() for b in blocks if b.title == goal.title}
            day = max(first, self.today)
            while day <= last and len(notes) < 6:
                if _WEEKLY_DAYS[day.weekday()] in wanted and day not in placed:
                    lo = max(datetime.combine(day, time(8), self.zone), self.now)
                    hi = datetime.combine(day, time(21), self.zone)
                    room = find_candidate_slots(lo, hi, goal.duration_minutes, self.events) if hi > lo else []
                    where = ", ".join(f"{fmt(r['start'].astimezone(self.zone))}–{fmt(r['end'].astimezone(self.zone))}"
                                      for r in room[:3]) or "none all day"
                    notes.append(f"{goal.title} not placed {day:%a %b %-d}; open stretches that day: {where}")
                day += timedelta(days=1)
        return ("Missed days — " + "; ".join(notes) + ".") if notes else ""
