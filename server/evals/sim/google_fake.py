"""An in-memory Google Calendar v3 service, for running Tonavo against a calendar
nobody owns.

It stands in for `googleapiclient`'s service object underneath the real
`GoogleCalendarClient`, so evaluations exercise the production read, write,
validation and undo code rather than a mock of it. It models the parts of
Google's behaviour that have actually bitten Tonavo:

- Repeating events expand into instances with ids "<series>_<UTC start>",
  carrying `recurringEventId` and `originalStartTime`.
- A repeating event is expanded in its own time zone, and Google refuses one
  that has no `timeZone` ("Missing time zone definition for start time.").
- The series' start always counts as an occurrence, even when it doesn't match
  the repeat rule (RFC 5545) — so moving a weekly Saturday series' start to a
  Friday yields one Friday plus the same Saturdays.
- Editing or cancelling a single instance stores an exception for it.
- Event times come back in the zone asked for with `timeZone`, else the
  calendar's own.
"""

from __future__ import annotations

import copy
import itertools
import json
import re
from datetime import date, datetime, timedelta, timezone
from types import SimpleNamespace
from zoneinfo import ZoneInfo

from dateutil.rrule import rrulestr
from googleapiclient.errors import HttpError

_INSTANCE_ID = re.compile(r"^(?P<series>.+)_(?P<stamp>\d{8}T\d{6}Z)$")
_CANCELLED = object()


def _error(status: int, message: str) -> HttpError:
    reason = {400: "Bad Request", 404: "Not Found"}.get(status, "Error")
    return HttpError(SimpleNamespace(status=status, reason=reason), json.dumps({"error": {"message": message}}).encode())


def _parse(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def _stamp(moment: datetime) -> str:
    return moment.astimezone(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


class _Call:
    def __init__(self, fn):
        self._fn = fn

    def execute(self):
        return self._fn()


class FakeCalendarService:
    """The slice of `build("calendar", "v3")` that Tonavo calls."""

    def __init__(self, time_zone: str = "America/Los_Angeles", calendar_id: str = "me@example.com") -> None:
        self.primary_id = calendar_id
        self.calendars: dict[str, dict] = {
            calendar_id: {"id": calendar_id, "summary": calendar_id, "timeZone": time_zone,
                          "accessRole": "owner", "primary": True, "backgroundColor": "#3f8f7a"},
        }
        self._events: dict[str, dict[str, dict]] = {calendar_id: {}}
        # (calendar, series id, original start stamp) -> edited instance or _CANCELLED
        self._exceptions: dict[tuple[str, str, str], object] = {}
        self._ids = itertools.count(1)
        #: Every write, in order — evaluation reads this to count side effects.
        self.write_log: list[tuple[str, str, str]] = []

    # --- calendars --------------------------------------------------------

    def add_calendar(self, calendar_id: str, summary: str, access_role: str = "writer") -> None:
        self.calendars[calendar_id] = {"id": calendar_id, "summary": summary, "timeZone": self._zone_name(self.primary_id),
                                      "accessRole": access_role, "primary": False, "backgroundColor": "#c9a227"}
        self._events.setdefault(calendar_id, {})

    def calendarList(self):
        return SimpleNamespace(list=lambda **_: _Call(lambda: {"items": [dict(c) for c in self.calendars.values()]}))

    def _resolve(self, calendar_id: str) -> str:
        cid = self.primary_id if calendar_id == "primary" else calendar_id
        if cid not in self.calendars:
            raise _error(404, f"Calendar {calendar_id} not found.")
        return cid

    def _zone_name(self, calendar_id: str) -> str:
        return self.calendars[self._resolve(calendar_id)]["timeZone"]

    # --- events -----------------------------------------------------------

    def events(self):
        return SimpleNamespace(list=self._list, get=self._get, insert=self._insert,
                               patch=self._patch, delete=self._delete)

    def _list(self, calendarId, timeMin, timeMax, singleEvents=True, orderBy=None, timeZone=None, **_):
        def run():
            cid = self._resolve(calendarId)
            zone = ZoneInfo(timeZone or self._zone_name(cid))
            lo, hi = _parse(timeMin), _parse(timeMax)
            items = [self._present(e, zone) for e in self.instances(cid, lo, hi)]
            items.sort(key=lambda e: e["start"].get("dateTime") or e["start"].get("date"))
            return {"items": items}
        return _Call(run)

    def _get(self, calendarId, eventId, **_):
        def run():
            cid = self._resolve(calendarId)
            return self._present(self._find(cid, eventId), ZoneInfo(self._zone_name(cid)))
        return _Call(run)

    def _insert(self, calendarId, body, sendUpdates=None, **_):
        def run():
            cid = self._resolve(calendarId)
            event = copy.deepcopy(body)
            self._check(event)
            event["id"] = f"evt{next(self._ids)}"
            event.setdefault("status", "confirmed")
            self._events[cid][event["id"]] = event
            self.write_log.append(("insert", cid, event["id"]))
            return copy.deepcopy(event)
        return _Call(run)

    def _patch(self, calendarId, eventId, body, sendUpdates=None, **_):
        def run():
            cid = self._resolve(calendarId)
            match = _INSTANCE_ID.match(eventId)
            if match and match["series"] in self._events[cid]:
                current = self._find(cid, eventId)
                updated = {**copy.deepcopy(current), **copy.deepcopy(body)}
                if _parse(updated["end"]["dateTime"]) <= _parse(updated["start"]["dateTime"]):
                    raise _error(400, "The specified time range is empty.")
                self._exceptions[(cid, match["series"], match["stamp"])] = updated
                self.write_log.append(("patch-instance", cid, eventId))
                return copy.deepcopy(updated)
            if eventId not in self._events[cid]:
                raise _error(404, "Not Found")
            updated = {**self._events[cid][eventId], **copy.deepcopy(body)}
            self._check(updated)
            self._events[cid][eventId] = updated
            self.write_log.append(("patch", cid, eventId))
            return copy.deepcopy(updated)
        return _Call(run)

    def _delete(self, calendarId, eventId, sendUpdates=None, **_):
        def run():
            cid = self._resolve(calendarId)
            match = _INSTANCE_ID.match(eventId)
            if match and match["series"] in self._events[cid]:
                self._exceptions[(cid, match["series"], match["stamp"])] = _CANCELLED
                self.write_log.append(("delete-instance", cid, eventId))
                return None
            if eventId not in self._events[cid]:
                raise _error(404, "Not Found")
            del self._events[cid][eventId]
            for key in [k for k in self._exceptions if k[0] == cid and k[1] == eventId]:
                del self._exceptions[key]
            self.write_log.append(("delete", cid, eventId))
            return None
        return _Call(run)

    # --- behaviour ----------------------------------------------------------

    @staticmethod
    def _check(event: dict) -> None:
        start = event.get("start") or {}
        if not (start.get("dateTime") or start.get("date")) or not (event.get("end") or {}):
            raise _error(400, "Missing start or end time.")
        end = event.get("end") or {}
        if start.get("dateTime") and end.get("dateTime") and _parse(end["dateTime"]) <= _parse(start["dateTime"]):
            raise _error(400, "The specified time range is empty.")
        if event.get("recurrence") and start.get("dateTime") and not start.get("timeZone"):
            raise _error(400, "Missing time zone definition for start time.")
        if event.get("recurrence"):
            try:
                rrulestr("\n".join(event["recurrence"]), dtstart=datetime(2026, 1, 1, tzinfo=timezone.utc), forceset=True)
            except (ValueError, TypeError) as exc:
                raise _error(400, f"Invalid recurrence rule: {exc}") from exc

    def _find(self, cid: str, event_id: str) -> dict:
        if event_id in self._events[cid]:
            return self._events[cid][event_id]
        match = _INSTANCE_ID.match(event_id)
        if match and match["series"] in self._events[cid]:
            key = (cid, match["series"], match["stamp"])
            edited = self._exceptions.get(key)
            if edited is _CANCELLED:
                raise _error(404, "Not Found")
            if edited is not None:
                return edited
            series = self._events[cid][match["series"]]
            original = datetime.strptime(match["stamp"], "%Y%m%dT%H%M%SZ").replace(tzinfo=timezone.utc)
            return self._instance(series, original)
        raise _error(404, "Not Found")

    def _instance(self, series: dict, start: datetime) -> dict:
        zone = ZoneInfo(series["start"].get("timeZone") or "UTC")
        length = _parse(series["end"]["dateTime"]) - _parse(series["start"]["dateTime"])
        local = start.astimezone(zone)
        instance = {k: copy.deepcopy(v) for k, v in series.items() if k not in ("recurrence", "id")}
        instance.update({
            "id": f"{series['id']}_{_stamp(start)}",
            "recurringEventId": series["id"],
            "originalStartTime": {"dateTime": local.isoformat(), "timeZone": zone.key},
            "start": {"dateTime": local.isoformat(), "timeZone": zone.key},
            "end": {"dateTime": (local + length).isoformat(), "timeZone": zone.key},
        })
        return instance

    def _occurrences(self, series: dict, lo: datetime, hi: datetime) -> list[datetime]:
        if "date" in series["start"]:
            first = date.fromisoformat(series["start"]["date"])
            rule = rrulestr("\n".join(series["recurrence"]), dtstart=datetime.combine(first, datetime.min.time()), forceset=True)
            days = [d.date() for d in rule.between(lo.replace(tzinfo=None) - timedelta(days=1), hi.replace(tzinfo=None), inc=True)]
            return [datetime.combine(d, datetime.min.time(), tzinfo=timezone.utc) for d in days]
        zone = ZoneInfo(series["start"].get("timeZone") or "UTC")
        dtstart = _parse(series["start"]["dateTime"]).astimezone(zone)
        rule = rrulestr("\n".join(series["recurrence"]), dtstart=dtstart, forceset=True)
        rule.rdate(dtstart)  # RFC 5545: DTSTART is always the first instance
        length = _parse(series["end"]["dateTime"]) - _parse(series["start"]["dateTime"])
        return list(rule.between((lo - length).astimezone(zone), hi.astimezone(zone), inc=True))

    def instances(self, cid: str, lo: datetime, hi: datetime) -> list[dict]:
        """Every event or instance overlapping [lo, hi), exceptions applied."""
        out: list[dict] = []
        for event in self._events[cid].values():
            if event.get("status") == "cancelled":
                continue
            if not event.get("recurrence"):
                if self._overlaps(event, lo, hi):
                    out.append(event)
                continue
            if "date" in event["start"]:
                for day in self._occurrences(event, lo, hi):
                    copy_ = {k: v for k, v in event.items() if k != "recurrence"}
                    length = date.fromisoformat(event["end"]["date"]) - date.fromisoformat(event["start"]["date"])
                    copy_.update({"id": f"{event['id']}_{day.strftime('%Y%m%d')}", "recurringEventId": event["id"],
                                  "start": {"date": day.date().isoformat()},
                                  "end": {"date": (day.date() + length).isoformat()}})
                    if self._overlaps(copy_, lo, hi):
                        out.append(copy_)
                continue
            seen: set[str] = set()
            for start in self._occurrences(event, lo, hi):
                stamp = _stamp(start)
                seen.add(stamp)
                edited = self._exceptions.get((cid, event["id"], stamp))
                if edited is _CANCELLED:
                    continue
                instance = edited if edited is not None else self._instance(event, start)
                if self._overlaps(instance, lo, hi):
                    out.append(instance)
            # Exceptions moved into this window from an original time outside it.
            for (ecid, series_id, stamp), edited in self._exceptions.items():
                if ecid == cid and series_id == event["id"] and stamp not in seen and edited is not _CANCELLED:
                    if self._overlaps(edited, lo, hi):
                        out.append(edited)
        return out

    @staticmethod
    def _overlaps(event: dict, lo: datetime, hi: datetime) -> bool:
        if "date" in event["start"]:
            start = datetime.combine(date.fromisoformat(event["start"]["date"]), datetime.min.time(), tzinfo=lo.tzinfo)
            end = datetime.combine(date.fromisoformat(event["end"]["date"]), datetime.min.time(), tzinfo=lo.tzinfo)
        else:
            start, end = _parse(event["start"]["dateTime"]), _parse(event["end"]["dateTime"])
        return start < hi and end > lo

    @staticmethod
    def _present(event: dict, zone: ZoneInfo) -> dict:
        shown = copy.deepcopy(event)
        for edge in ("start", "end", "originalStartTime"):
            value = shown.get(edge)
            if value and "dateTime" in value:
                value["dateTime"] = _parse(value["dateTime"]).astimezone(zone).isoformat()
        return shown

    def series(self, cid: str | None = None) -> list[dict]:
        """Every repeating event's master record, for evaluation checks."""
        return [copy.deepcopy(e) for e in self._events[cid or self.primary_id].values() if e.get("recurrence")]
